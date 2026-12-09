"""DSPy written by hand for each parity case, a case a line on stdin, its outcomes and warnings a line on stdout."""

import base64
import contextlib
import inspect
import io
import json
import logging
import os
import random
import sys
import tempfile
import threading
import time
import types
from collections.abc import Callable, Iterator, Mapping
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from functools import partial
from logging.handlers import BufferingHandler
from pathlib import Path
from typing import Any, Final, Literal, NotRequired, Optional, TypedDict, cast, final
from warnings import filterwarnings

import dspy
import numpy as np
import optuna
import pydantic
from dspy.datasets import DataLoader
from dspy.evaluate import SemanticF1
from dspy.experimental import Choice, Noul, ReAnchor, Score
from dspy.lm15 import CacheConfig
from dspy.propose import grounded_proposer, utils
from dspy.teleprompt import Teleprompter, simba_utils
from dspy.teleprompt.gepa.gepa_utils import DspyAdapter
from dspy.utils.dummies import DummyLM
from optuna.exceptions import ExperimentalWarning

from dspy_rb.server.ruby import RubyError

type Json = str | int | float | bool | None | list[Json] | dict[str, Json]
type Texts = dict[str, str]

# Unset, LiteLLM fetches its cost map and beta headers from GitHub as it loads, changing requests.
LITELLM_OFFLINE: Final = {
    "LITELLM_OFFLINE_MODE": "true",
    "LITELLM_LOCAL_MODEL_COST_MAP": "True",
    "LITELLM_LOCAL_ANTHROPIC_BETA_HEADERS": "True",
}
THREADS: Final = 8
PASSAGES: Final[dict[str, list[str]]] = {
    "tides": ["The Moon's pull raises the sea.", "Most coasts see two tides a day."],
    "nothing": [],
}
ADAPTERS: Final = {
    "chat": dspy.ChatAdapter,
    "json": dspy.JSONAdapter,
    "xml": dspy.XMLAdapter,
}


@final
class LMCase(TypedDict):
    """An LM as the case gives it: the model, DSPy's options, and the variable naming its key."""

    model: str
    options: dict[str, Json]
    api_key_env: NotRequired[str]


class AdapterCase(TypedDict):
    """An adapter as the case gives it."""

    kind: Literal["chat", "json", "xml"]
    options: dict[str, Json]


@final
class DummyLMCase(TypedDict):
    """A DummyLM as the case gives it: its answers, in order or by a text, and DSPy's options for it."""

    answers: list[dict[str, object]] | dict[str, dict[str, object]]
    follow_examples: NotRequired[bool]
    reasoning: NotRequired[bool]
    adapter: NotRequired[AdapterCase]


class Run(TypedDict):
    """One call: its inputs, and the texts applied to the program first."""

    inputs: dict[str, Json]
    texts: NotRequired[Texts]


class Case(TypedDict):
    """One line on stdin: the reference to build, how to run it, and the source DSPy's proposer reads, as Ruby's."""

    reference: str
    lm: LMCase | DummyLMCase
    adapter: AdapterCase | None
    runs: list[Run]
    source: str | None


class _Order(dspy.Signature):
    topic: str = dspy.InputField()
    audience: str = dspy.InputField()
    title: str = dspy.OutputField()
    summary: str = dspy.OutputField()


class _OrderSwapped(dspy.Signature):
    audience: str = dspy.InputField()
    topic: str = dspy.InputField()
    title: str = dspy.OutputField()
    summary: str = dspy.OutputField()


class _Described(dspy.Signature):
    ticket: str = dspy.InputField(desc="The customer's own words.")
    category: str = dspy.OutputField()
    urgency: str = dspy.OutputField(desc="low, medium or high")


class _Typed(dspy.Signature):
    text: str = dspy.InputField()
    count: int = dspy.InputField()
    ratio: float = dspy.InputField()
    urgent: bool = dspy.InputField()
    tags: list[str] = dspy.InputField()
    scores: dict[str, int] = dspy.InputField()
    note: str | None = dspy.InputField()
    label: Literal["billing", "bug", "other"] = dspy.OutputField()
    confidence: float = dspy.OutputField()


class Address(pydantic.BaseModel):  # noqa: D101 - a docstring would be its description, which a Ruby record has none of.
    city: str
    zip: str = "00000"


class Contact(pydantic.BaseModel):  # noqa: D101 - as Address's.
    name: str = pydantic.Field(description="Full name")
    email: Optional[str] = None  # noqa: UP045 - as DSPy's tutorial writes it.
    stars: float
    addresses: list[Address] = []
    urgency: Literal["low", "high"]


class FlightDate(pydantic.BaseModel):  # noqa: D101 - as Address's.
    day: int


class Fare(pydantic.BaseModel):  # noqa: D101 - as Address's.
    currency: str
    amount: float
    refundable: bool = False


class _Normalize(dspy.Signature):
    """Normalize the contact."""

    contact: Contact = dspy.InputField()
    clean: Contact = dspy.OutputField()


class _Contacted(dspy.Module):
    """A program given its contact as JSON carries it, made the model a DSPy user makes of it."""

    def __call__(self, **kwargs: object) -> dspy.Prediction:
        return super().__call__(**{**kwargs, "contact": Contact(**cast("dict[str, Any]", kwargs["contact"]))})


class _ContactedPredict(_Contacted, dspy.Predict): ...


class _Whole(dspy.Module):
    """A control given its contact as a dict, its stars a whole number, as a model's dump never shows them."""

    def __call__(self, **kwargs: object) -> dspy.Prediction:
        return super().__call__(**{**kwargs, "contact": {**cast("dict[str, Any]", kwargs["contact"]), "stars": 4}})


class _WholePredict(_Whole, dspy.Predict): ...


def quote_fare(date: FlightDate) -> Fare:
    """Quote the fare for the flight on the date."""
    return Fare(amount=date.day * 200, currency="USD")


def _quote_fare_whole(date: FlightDate) -> dict[str, object]:
    return {"currency": "USD", "amount": date.day * 200, "refundable": False}


class _TypedLoose(dspy.Signature):
    text: str = dspy.InputField()
    count: str = dspy.InputField()
    ratio: float = dspy.InputField()
    urgent: bool = dspy.InputField()
    tags: list[str] = dspy.InputField()
    scores: dict[str, int] = dspy.InputField()
    note: str | None = dspy.InputField()
    label: Literal["billing", "bug", "other"] = dspy.OutputField()
    confidence: float = dspy.OutputField()


class _Given(dspy.Signature):
    """Answer in one word."""

    question: str = dspy.InputField()
    answer: str = dspy.OutputField()


class _Values(dspy.Signature):
    text: str = dspy.InputField()
    empty: str = dspy.InputField()
    count: int = dspy.InputField()
    big: int = dspy.InputField()
    ratio: float = dspy.InputField()
    tiny: float = dspy.InputField()
    flag: bool = dspy.InputField()
    off: bool = dspy.InputField()
    missing: str | None = dspy.InputField()
    items: list[str] = dspy.InputField()
    nested: dict[str, list[int]] = dspy.InputField()
    echo: str = dspy.OutputField()


class _Query(dspy.Signature):
    question: str = dspy.InputField()
    query: str = dspy.OutputField()


class _Answer(dspy.Signature):
    question: str = dspy.InputField()
    passages: list[str] = dspy.InputField()
    answer: str = dspy.OutputField()


class _Triage(dspy.Signature):
    ticket: str = dspy.InputField()
    urgent: bool = dspy.OutputField(desc="Must a person act today?")
    category: Literal["billing", "bug"] = dspy.OutputField()


class _Urgency(dspy.Signature):
    ticket: str = dspy.InputField()
    urgent: bool = dspy.OutputField(desc="Must a person act today?")


class _QA(dspy.Signature):
    question: str = dspy.InputField()
    context: list[str] = dspy.InputField()
    answer: str = dspy.OutputField()


class _Conversation(dspy.Signature):
    message: str = dspy.InputField()
    thread: dspy.History = dspy.InputField()
    reply: str = dspy.OutputField()


class _Threaded(dspy.Module):
    """A program given its thread as JSON carries it, which the gem's Python makes DSPy's History."""

    def __call__(self, **kwargs: object) -> dspy.Prediction:
        return super().__call__(**{**kwargs, "thread": dspy.History(**cast("dict[str, Any]", kwargs["thread"]))})


class _ThreadedPredict(_Threaded, dspy.Predict): ...


class _ThreadedChainOfThought(_Threaded, dspy.ChainOfThought): ...


class _ThreadedReAct(_Threaded, dspy.ReAct): ...


MEDIA: Final = Path(__file__).parents[4] / "spec" / "fixtures" / "media"


class _Viewed(dspy.Signature):
    photo: dspy.Image = dspy.InputField()
    clip: Optional[dspy.Audio] = dspy.InputField()  # noqa: UP045 - the form DSPy parses Ruby's Optional[...] into.
    papers: list[dspy.File] = dspy.InputField()
    answer: str = dspy.OutputField()


# Each run's media, as a DSPy user makes them.
VIEWS: Final[dict[str, Callable[[], dict[str, object]]]] = {
    "paths": lambda: {
        "photo": dspy.Image.from_path(str(MEDIA / "photo.png")),
        "clip": dspy.Audio.from_path(str(MEDIA / "clip.wav")),
        "papers": [dspy.File.from_path(str(MEDIA / "paper.pdf")), dspy.File.from_file_id("file-123")],
    },
    "bytes": lambda: {
        "photo": dspy.Image((MEDIA / "photo.gif").read_bytes()),
        "clip": None,
        "papers": [
            dspy.File(f"data:application/pdf;base64,{base64.b64encode((MEDIA / 'paper.pdf').read_bytes()).decode()}"),
        ],
    },
    "arrays": lambda: {
        "photo": dspy.Image("https://example.com/cat.png"),
        "clip": dspy.Audio.from_array(np.array([[0.5, -0.5], [0.25, -0.25]]), 8000),
        "papers": [],
    },
    "packed": lambda: {
        "photo": dspy.Image.from_path(str(MEDIA / "photo.png")),
        "clip": dspy.Audio.from_array(np.array([1000, -1000, 0], dtype="int16"), 8000, format="flac"),
        "papers": [],
    },
    "positional": lambda: {
        "photo": dspy.Image.from_path(str(MEDIA / "photo.png")),
        "clip": dspy.Audio(np.array([0.1, 0.2], dtype="float32")),
        "papers": [],
    },
}


class _Viewing(dspy.Module):
    """A Predict at `view` given a run's media, its photo as its data URI in text where `as_text` asks."""

    def __init__(self, *, as_text: bool = False) -> None:
        super().__init__()
        self.as_text = as_text
        self.view = dspy.Predict(_Viewed.with_updated_fields("photo", type_=str) if as_text else _Viewed)

    def forward(self, run: str) -> dspy.Prediction:
        given = VIEWS[run]()

        if self.as_text:
            given["photo"] = cast("dspy.Image", given["photo"]).url

        return self.view(**given)


def shelf() -> list[dspy.Image]:
    """Look at the shelf."""
    return [dspy.Image("https://example.com/shelf.png"), dspy.Image.from_path(str(MEDIA / "photo.png"))]


def _shelf_fields() -> list[dict[str, str]]:
    return [{"url": each.url} for each in shelf()]


def _shelf_noted() -> dspy.Prediction:
    return dspy.Prediction(pic=dspy.Image.from_path(str(MEDIA / "photo.png")), note="a shelf")


class _Shelving(dspy.Module):
    """A ReAct given a photo made as its call comes, over a shelf named as it is, its history given on if asked."""

    def __init__(self, tool: Callable[..., object] = shelf, *, follow: bool = False) -> None:
        super().__init__()
        self.agent = dspy.ReAct("photo: dspy.Image -> answer", tools=[tool], max_iters=3)
        followed = "photo: dspy.Image, history: dspy.History, turn_budget -> next_thought, answer"

        self.follow = dspy.Predict(followed) if follow else None

    def forward(self, question: str) -> dspy.Prediction:
        del question
        photo = dspy.Image.from_path(str(MEDIA / "photo.png"))
        result = self.agent(photo=photo)

        if self.follow is None:
            return result

        return self.follow(photo=photo, history=result.history, turn_budget="Turn 9.")


def _pictured(example: dspy.Example, prediction: dspy.Prediction) -> bool:
    del example
    first = prediction.history.messages[0]
    shown = first["tool_calls"].tool_call_results.tool_call_results[0].value

    return all(isinstance(each, dspy.Image) for each in [first["photo"], *shown])


def _seen(example: dspy.Example, prediction: dspy.Prediction, trace: list[Any]) -> bool:
    return isinstance(trace[0][1]["photo"], dspy.Image) and _pictured(example, prediction)


# Demos complete, with extra fields, with dspy_ fields and missing one, and with an empty list.
DEMOS: Final = [
    dspy.Example(question="Capital of Italy?", context=["Rome is Italy's capital."], answer="Rome").with_inputs(
        "question",
        "context",
    ),
    dspy.Example(
        question="Capital of Spain?",
        context=["Madrid."],
        answer="Madrid",
        reasoning="Spain's capital is Madrid.",
        augmented=True,
    ),
    dspy.Example(question="Capital of Peru?", answer="Lima", dspy_uuid="u-1", dspy_split="train"),
    dspy.Example(question="Capital of Chile?", context=[], answer="Santiago"),
]

# The same demos, a list in each joined into one text.
JOINED: Final = [
    DEMOS[0].copy(context="Rome is Italy's capital."),
    DEMOS[1].copy(context="Madrid."),
    *DEMOS[2:],
]


class _Single(dspy.Module):
    def __init__(self) -> None:
        super().__init__()
        self.answer = dspy.Predict("question -> answer")

    def forward(self, question: str) -> dspy.Prediction:
        return self.answer(question=question)


class _Both(dspy.Module):
    def __init__(self, first: Texts | None = None) -> None:
        super().__init__()
        texts = first or {}
        signature = dspy.make_signature("question -> answer")

        if "answer" in texts:
            self.answer = dspy.Predict(signature.with_instructions(texts["answer"]))
        else:
            self.answer = dspy.Predict(signature)

        if "reason.predict" in texts:
            self.reason = dspy.ChainOfThought(signature.with_instructions(texts["reason.predict"]))
        else:
            self.reason = dspy.ChainOfThought(signature)

    def forward(self, question: str) -> dspy.Prediction:
        self.answer(question=question)
        return self.reason(question=question)


class _Desk(dspy.Module):
    def __init__(self, *, criteria: bool = True) -> None:
        super().__init__()
        self.triage = dspy.Predict(_Urgency)
        self.triage.fields["urgent"] = {}

        if criteria:
            self.triage.set_criteria("urgent", {"true": "Nobody can use the site."})

    def forward(self, ticket: str) -> dspy.Prediction:
        return self.triage(ticket=ticket)


class _TwoStep(dspy.Module):
    def __init__(self) -> None:
        super().__init__()
        self.generate_query = dspy.Predict(_Query)
        self.answer = dspy.ChainOfThought(_Answer)

    def forward(self, question: str) -> dspy.Prediction:
        query = self.generate_query(question=question).query

        return self.answer(question=question, passages=PASSAGES.get(query, []))


class _Looped(dspy.Module):
    def __init__(self) -> None:
        super().__init__()
        self.think = dspy.Predict("question, steps -> thought")
        self.answer = dspy.Predict("question, steps -> answer")

    def forward(self, question: str) -> dspy.Prediction:
        steps: list[str] = []

        steps.append(self.think(question=question, steps=steps).thought)

        answered = self.answer(question=question, steps=steps)

        steps.append(answered.answer)

        return answered


class _Stepped(dspy.Module):
    def __init__(self) -> None:
        super().__init__()
        self.think = dspy.ChainOfThought("question -> answer")
        self.answer = dspy.Predict("question, steps -> answer")

    def forward(self, question: str) -> dspy.Prediction:
        thought = self.think(question=question)
        steps = [{"reasoning": thought.reasoning}]
        answered = self.answer(question=question, steps=steps)

        steps.append({"answer": answered.answer})

        if answered.answer == "No idea":
            message = "No answer"

            raise RuntimeError(message)

        return dspy.Prediction(**dict(answered.items()), reasoning=thought.reasoning, steps=steps)


# Sixteen questions, half of them France's, as an evaluate's devset.
CAPITALS: Final = [
    dspy.Example(question=f"Capital number {n}?", answer="Paris" if n % 2 == 0 else "Rome").with_inputs("question")
    for n in range(16)
]

# Questions answered by a response, the fields DSPy's SemanticF1 reads.
RESPONSES: Final = [
    dspy.Example(question=f"Capital number {n}?", response="Paris" if n % 2 == 0 else "Rome").with_inputs("question")
    for n in range(2)
]


@dataclass
class Peak:
    """A metric that waits a moment for company, so the most calls in flight at once show how many workers ran."""

    # One more than the fewest workers a case runs, and how long a call waits for it.
    crowd: int = 5
    wait: float = 0.3
    most: int = 0
    _present: int = 0
    _arrived: threading.Condition = field(default_factory=threading.Condition)

    def __call__(self, example: dspy.Example, prediction: dspy.Prediction) -> bool:
        """Wait for company, noting the most calls present at once, and score an exact answer."""
        with self._arrived:
            self._present += 1
            self.most = max(self.most, self._present)
            ends = time.monotonic() + self.wait

            self._arrived.notify_all()

            while self._present < self.crowd and time.monotonic() < ends:
                self._arrived.wait(ends - time.monotonic())

            self._present -= 1

        return bool(example.answer == prediction.answer)


class Crowd(Peak):
    """The same metric under another name, which DSPy's saved file shows."""


@dataclass(eq=False)
class _Evaluated(dspy.Module):
    """DSPy's Evaluate of a program, its result as outputs, as the Ruby case gives them."""

    program: dspy.Module
    devset: list[dspy.Example]
    metric: Callable[..., object]
    options: dict[str, object] = field(default_factory=dict[str, object])
    overrides: dict[str, object] = field(default_factory=dict[str, object])
    saved: bool = False

    def named_predictors(self) -> list[tuple[str, dspy.Predict]]:
        """Name the program's predictors as the program itself names them."""
        return self.program.named_predictors()

    def forward(self) -> dspy.Prediction:
        """Evaluate the program, made with the options and called with the overrides, as DSPy's docs do."""
        lm = cast("dspy.BaseLM", dspy.settings.lm)

        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "saved.json"
            overrides = {**self.overrides, "save_as_json": str(path)} if self.saved else self.overrides
            result = dspy.Evaluate(devset=self.devset, metric=self.metric, **self.options)(self.program, **overrides)
            extras: dict[str, object] = {"saved": json.loads(path.read_text())} if self.saved else {}

        if isinstance(self.metric, Peak):
            extras["peak"] = self.metric.most

        results = cast("list[tuple[dspy.Example, dspy.Prediction, object]]", result.results)
        rows = [[dict(prediction.items()), _score(score)] for _, prediction, score in results]

        return dspy.Prediction(score=result.score, rows=rows, calls=len(lm.history), **extras)


# Labeled rows for demos: a question, its query, the passages that came back, and the answer.
LABELED: Final = [
    dspy.Example(question=question, query=query, passages=passages, answer=answer).with_inputs("question")
    for question, query, passages, answer in [
        ("What pulls the sea?", "tides", ["The Moon's pull raises the sea."], "The Moon"),
        ("How often does the sea rise?", "tides", ["Most coasts see two tides a day."], "Twice a day"),
        ("What lights the day?", "sun", ["The Sun lights the day."], "The Sun"),
        ("What is the sky made of?", "air", [], "Unknown"),
    ]
]


# Three tickets, the first alone urgent.
TICKETS: Final = [
    dspy.Example(ticket=ticket, urgent=index == 0).with_inputs("ticket")
    for index, ticket in enumerate(["The site is down.", "Change my email.", "Add dark mode."])
]


def _urgent(example: dspy.Example, prediction: dspy.Prediction) -> bool:
    return bool(example.urgent == prediction.urgent)


@dataclass(eq=False)
class _Compiled(dspy.Module):
    """DSPy's compile of a program on LABELED, then a call of what it gave, as the Ruby case gives them."""

    program: dspy.Module

    # Made as it compiles, where it reads the LM then in force.
    optimizer: Teleprompter | Callable[[], Teleprompter]
    compiling: dict[str, object] = field(default_factory=dict[str, object])
    trainset: list[dspy.Example] = field(default_factory=lambda: LABELED)

    def named_predictors(self) -> list[tuple[str, dspy.Predict]]:
        """Name the program's predictors as the program itself names them."""
        return self.program.named_predictors()

    def forward(self, **inputs: object) -> dspy.Prediction:
        """Compile the program, then call what it gave, with its texts, demos, fields, mark and results."""
        # What DSPy prints as it makes an optimizer and compiles is dropped, apart from the answers this script writes.
        with contextlib.redirect_stdout(io.StringIO()):
            optimizer = self.optimizer if isinstance(self.optimizer, Teleprompter) else self.optimizer()
            compiled = optimizer.compile(self.program, trainset=self.trainset, **self.compiling)

        # A demo BootstrapFewShotWithOptuna picks is a dict (teleprompt_optuna.py:55), any other an Example.
        demos = {
            name: [demo if isinstance(demo, dict) else dict(demo.items(include_dspy=True)) for demo in leaf.demos]
            for name, leaf in compiled.named_predictors()
        }

        found = getattr(compiled, "detailed_results", None)
        results = {} if found is None else {"results": found.to_dict()}

        # ReAnchor's report, which DSPy keeps on the optimizer, not the program.
        if isinstance(optimizer, ReAnchor):
            results["report"] = optimizer.report

        return dspy.Prediction(
            **dict(compiled(**inputs).items()),
            instructions={name: leaf.signature.__doc__ for name, leaf in compiled.named_predictors()},
            demos=demos,
            fields={name: leaf.fields for name, leaf in compiled.named_predictors()},
            compiled=compiled._compiled,  # noqa: SLF001 - DSPy's own mark, as the Ruby case reads it.
            **results,
        )


# 1 when the trace shows each call its steps as they ended, one added by each call, else 0.
def _ended(example: dspy.Example, prediction: dspy.Prediction, trace: list[Any] | None = None) -> int:
    del example, prediction

    steps = trace or []

    return int(all(len(step[1]["steps"]) == len(steps) for step in steps))


def _traced(example: dspy.Example, prediction: dspy.Prediction, trace: list[object] | None = None) -> int:
    steps = len(_TwoStep().named_predictors())

    return 1 if trace is not None and len(trace) == steps and example.answer == prediction.answer else 0


def _untraced(example: dspy.Example, prediction: dspy.Prediction, trace: list[object] | None = None) -> int:
    del trace

    return _traced(example, prediction)


class _Taught(Mapping[str, object]):
    """Teacher settings whose LM, read as DSPy runs the teacher, is a copy of the one in force, as the Ruby case has."""

    def __getitem__(self, key: str) -> object:
        """Give the copy for `lm`, the one key."""
        if key != "lm":
            raise KeyError(key)

        return cast("dspy.BaseLM", dspy.settings.lm).copy(temperature=0.5)

    def __iter__(self) -> Iterator[str]:
        """Give the one key."""
        return iter(["lm"])

    def __len__(self) -> int:
        """Count the one key."""
        return 1


# 1.0 for the right answer, else 0.0; asked about one predictor, after the trace, naming it and its step count.
def _by_predictor(example: dspy.Example, prediction: dspy.Prediction, *given: object) -> float | dspy.Prediction:
    score = 1.0 if example.answer == prediction.answer else 0.0
    pred_name, pred_trace = (*given, None, None, None)[1:3]

    if pred_name is None:
        return score

    steps = len(cast("list[object]", pred_trace))

    return dspy.Prediction(score=score, feedback=f"{pred_name}, {steps}: {example.answer}.")


# TwoStep evolved by GEPA on LABELED, its first two rows the valset, reflecting on the LM in force.
def _evolved(seed: int = 0) -> dspy.Module:
    def made() -> Teleprompter:
        options = {"max_metric_calls": 12, "reflection_minibatch_size": 4, "add_format_failure_as_feedback": True}

        return dspy.GEPA(metric=_by_predictor, reflection_lm=dspy.settings.lm, track_stats=True, seed=seed, **options)

    return _Compiled(_TwoStep(), made, {"valset": LABELED[:2]})


# A Module's ReAct given a photo evolved by GEPA on a row it gets wrong, its proposer shown the photo, then right.
def _evolved_pictured() -> dspy.Module:
    def made() -> Teleprompter:
        options = {"max_metric_calls": 4, "reflection_minibatch_size": 1, "track_stats": True}

        return dspy.GEPA(metric=_by_predictor, reflection_lm=dspy.settings.lm, **options)

    trainset = [dspy.Example(question="What is on the shelf?", answer="A cup.").with_inputs("question")]

    return _Compiled(_Shelving(), made, {"valset": trainset}, trainset)


# TwoStep given MIPROv2's instructions and demos on LABELED, its first two rows the valset, in one trial.
def _proposed(*, aware: bool = True) -> dspy.Module:
    def made() -> Teleprompter:
        return dspy.MIPROv2(metric=_by_predictor, auto=None, num_candidates=3)

    compiling: dict[str, object] = {"valset": LABELED[:2], "num_trials": 1, "minibatch": False}

    return _Compiled(_TwoStep(), made, {**compiling, "program_aware_proposer": aware})


# The case's source where it gives one, as the gem gives a Ruby program's, else DSPy's own reading of a module's.
def _source(given: str | None, module: dspy.Module) -> str:
    return utils.get_dspy_source_code(module) if given is None else given


# The case's source where it gives one, as the gem gives a Ruby program's class, else Python's own reading of a class.
def _class_source(given: str | None, cls: type[object]) -> str:
    return inspect.getsource(cls) if given is None else given


# LABELED with a ChainOfThought's reasoning and a ReAct's history among each row's labels, as predictions give them.
TAUGHT: Final = [
    row.copy(
        reasoning=dspy.Reasoning(content=f"Because {row.answer}."),
        history=dspy.History(messages=[{"question": row.question, "answer": row.answer}]),
    )
    for row in LABELED
]


# As _by_predictor scores it, with the prediction's steps and the example's history, which SIMBA shows; 0 on a raise.
def _noted(example: dspy.Example, prediction: dspy.Prediction | None) -> float | dspy.Prediction:
    if prediction is None:
        return 0.0

    score = _by_predictor(example, prediction)

    return dspy.Prediction(score=score, steps=prediction.steps, history=example.history)


# The program given SIMBA's rule for one row, run on two models, then each program scored on its trainset.
def _reflected(
    program: dspy.Module,
    metric: Callable[..., object] = _by_predictor,
    trainset: list[dspy.Example] = LABELED,
) -> dspy.Module:
    def made() -> Teleprompter:
        return dspy.SIMBA(metric=metric, bsize=1, num_candidates=2, max_steps=1, max_demos=0)

    return _Compiled(program, made, trainset=trainset)


# TwoStep given the best of BootstrapFewShotWithRandomSearch's three candidates from -2 on LABELED's first two rows.
def _searched() -> dspy.Module:
    def made() -> Teleprompter:
        return dspy.BootstrapFewShotWithRandomSearch(metric=_by_predictor, num_candidate_programs=1)

    return _Compiled(_TwoStep(), made, {"valset": LABELED[:2], "restrict": range(-2, 1)})


# TwoStep given BootstrapFewShotWithOptuna's pick, in one trial, of the one demo bootstrapped for each predictor.
def _picked() -> dspy.Module:
    def made() -> Teleprompter:
        return dspy.BootstrapFewShotWithOptuna(metric=_by_predictor, max_labeled_demos=0, num_candidate_programs=1)

    return _Compiled(_TwoStep(), made, {"max_demos": 1})


# TwoStep bootstrapped on LABELED over two rounds, from a TwoStep of its own as the teacher, marked compiled if said.
def _bootstrapped(metric: Callable[..., int], *, marked: bool = False) -> dspy.Module:
    teacher = _TwoStep()
    optimizer = dspy.BootstrapFewShot(metric=metric, max_rounds=2, teacher_settings=_Taught())

    teacher._compiled = marked  # noqa: SLF001 - DSPy's own mark, which a control sets.

    return _Compiled(_TwoStep(), optimizer, {"teacher": teacher})


@dataclass
class _GivenBack(Teleprompter):
    """An optimizer whose copy holds each step's own LM where DSPy's copy holds none, as the gem gives it back."""

    optimizer: Teleprompter

    def compile(self, student: dspy.Module, *, trainset: list[dspy.Example], **options: object) -> dspy.Module:
        """Compile with the optimizer, then give each step of the copy that holds no LM the student's own."""
        compiled = self.optimizer.compile(student, trainset=trainset, **options)

        for (_, leaf), (_, given) in zip(compiled.named_predictors(), student.named_predictors(), strict=True):
            leaf.lm = leaf.lm or given.lm

        return compiled


@dataclass(eq=False)
class _Owned(dspy.Module):
    """TwoStep, its query step holding a copy of the LM in force, bootstrapped from a teacher's LM, then called."""

    # A control's: the teacher keeping the step's LM through DSPy's reset; or the copy given none back.
    kept: bool = False
    given_back: bool = True

    def __post_init__(self) -> None:
        """Make the TwoStep, as the Ruby case's is made."""
        super().__init__()
        self.program = _TwoStep()

    def named_predictors(self) -> list[tuple[str, dspy.Predict]]:
        """Name the program's predictors as the program itself names them."""
        return self.program.named_predictors()

    def forward(self, **inputs: object) -> dspy.Prediction:
        """Give the query step its LM, made from the one in force, then compile and call as _Compiled does."""
        own = cast("dspy.BaseLM", dspy.settings.lm).copy(temperature=0.2)
        bootstrap = dspy.BootstrapFewShot(metric=_traced, max_rounds=2, teacher_settings=_Taught())
        optimizer = _GivenBack(bootstrap) if self.given_back else bootstrap

        self.program.generate_query.lm = own

        return _Compiled(self.program, optimizer, {"teacher": _teacher(own)} if self.kept else {})(**inputs)


# The teacher BootstrapFewShot makes of its student (teleprompt/bootstrap.py:103-109), the step's LM kept on it.
def _teacher(own: dspy.BaseLM) -> dspy.Module:
    teacher = cast("_TwoStep", dspy.LabeledFewShot(k=16).compile(_TwoStep(), trainset=LABELED))

    teacher.generate_query.lm = own
    teacher._compiled = True  # noqa: SLF001 - DSPy's own mark, so BootstrapFewShot takes this teacher as it is.

    return teacher


@dataclass(eq=False)
class _Saved(dspy.Module):
    """A program loaded from a file DSPy saved, then called, as the Ruby case gives them."""

    program: dspy.Module
    text: str

    def named_predictors(self) -> list[tuple[str, dspy.Predict]]:
        """Name the program's predictors as the program itself names them."""
        return self.program.named_predictors()

    def forward(self, **inputs: object) -> dspy.Prediction:
        """Call the program, giving its outputs, the file's text, and the program's mark."""
        return dspy.Prediction(
            **dict(self.program(**inputs).items()),
            saved=self.text,
            compiled=self.program._compiled,  # noqa: SLF001 - DSPy's own mark, as the Ruby case reads it.
        )


@dataclass(eq=False)
class _Stored(dspy.Module):
    """A ReAct over a photo bootstrapped with _seen on the photo, saved, then loaded into the ReAct and called on it."""

    tool: Callable[..., object] = shelf

    def __post_init__(self) -> None:
        """Make the ReAct, as the Ruby case's is made."""
        super().__init__()
        self.program = dspy.ReAct("photo: dspy.Image -> answer", tools=[self.tool])

    def named_predictors(self) -> list[tuple[str, dspy.Predict]]:
        """Name the ReAct's predictors as the ReAct itself names them."""
        return self.program.named_predictors()

    def forward(self) -> dspy.Prediction:
        """Compile, save and load the ReAct, then give its outputs on the photo and the file's text."""
        photo = dspy.Image.from_path(str(MEDIA / "photo.png"))
        trainset = [dspy.Example(photo=photo, answer="A mug.").with_inputs("photo")]

        # What DSPy prints as it compiles is dropped.
        with contextlib.redirect_stdout(io.StringIO()):
            compiled = dspy.BootstrapFewShot(metric=_seen, max_labeled_demos=0).compile(self.program, trainset=trainset)

        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "stored.json"

            compiled.save(str(path))
            self.program.load(str(path))

            return dspy.Prediction(**dict(self.program(photo=photo).items()), saved=path.read_text())


def _saved(*, prefix: bool = False, loads: bool = True, marked: bool = False) -> dspy.Module:
    """Compile a _TwoStep on LABELED and give it a text, save it, then load it into a _TwoStep of its own."""
    compiled = cast("_TwoStep", dspy.LabeledFewShot(k=2).compile(_TwoStep(), trainset=LABELED))
    query = compiled.generate_query
    loaded = _TwoStep()

    query.signature = query.signature.with_instructions("Write a search query.\n")

    if prefix:
        compiled.answer.predict.signature = compiled.answer.predict.signature.with_updated_fields("answer", prefix="A:")

    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "two_step.json"

        compiled.save(str(path))

        if loads:
            loaded.load(str(path))

        loaded._compiled = marked  # noqa: SLF001 - DSPy's own mark, which a control sets.

        return _Saved(loaded, path.read_text())


@dataclass(eq=False)
class _Generating(dspy.Module):
    """DSPy's lm(prompt, **options) of the LM in force, called directly: its outputs, and each call's cost."""

    options: dict[str, object] = field(default_factory=dict[str, object])

    def forward(self, prompt: str) -> dspy.Prediction:
        """Call the LM with the prompt and the options, reading each call's cost from the LM's own history."""
        lm = cast("dspy.BaseLM", dspy.settings.lm)
        outputs = lm(prompt, **self.options)

        return dspy.Prediction(outputs=outputs, costs=[entry["cost"] for entry in lm.history])


class _Priced(dspy.Module):
    """A predictor's answer, and what each of its calls' history entry holds under `key`: the cost's details."""

    def __init__(self, key: str = "cost_details") -> None:
        super().__init__()
        self.key = key
        self.answer = dspy.Predict("question -> answer")

    def forward(self, question: str) -> dspy.Prediction:
        """Answer, then read each entry of the LM's own history."""
        lm = cast("dspy.BaseLM", dspy.settings.lm)
        answer = self.answer(question=question).answer

        return dspy.Prediction(answer=answer, details=[entry.get(self.key) for entry in lm.history])


class _Outlined(dspy.Module):
    def __init__(self) -> None:
        super().__init__()
        self.answer = dspy.Predict("question -> answer")

    def forward(self, question: str) -> dspy.Prediction:
        lm = cast("dspy.BaseLM", dspy.settings.lm)
        outline = lm(f"Outline an answer to: {question}")[0]

        return self.answer(question=f"{question} {outline}")


# Twenty rows, as the Ruby case orders them.
ROWS: Final = list(range(20))


@dataclass(eq=False)
class _Drawn(dspy.Module):
    """Twenty rows in Python's orders: random.Random's shuffle and sample, and DSPy's train_test_split, by a seed."""

    seed: int = 0

    def forward(self) -> dspy.Prediction:
        """Order the rows as the Ruby case does, each draw from a fresh Random."""
        shuffled = list(ROWS)

        random.Random(self.seed).shuffle(shuffled)  # noqa: S311 - Python's own order is what is compared.
        sampled = random.Random(self.seed).sample(ROWS, 5)  # noqa: S311 - as above.
        rows = cast("list[dspy.Example]", list(ROWS))
        split = DataLoader().train_test_split(rows, train_size=0.75, random_state=self.seed)

        return dspy.Prediction(shuffled=shuffled, sampled=sampled, train=split["train"], test=split["test"])


@dataclass(eq=False)
class _FromCsv(dspy.Module):
    """A CSV file as DSPy's DataLoader reads it: each row's fields and input keys."""

    fields: list[str] | None = None

    def forward(self, path: str) -> dspy.Prediction:
        """Read the file, its tickets the inputs."""
        rows = DataLoader().from_csv(path, fields=self.fields, input_keys=("ticket",))

        return dspy.Prediction(
            rows=[dict(row.items()) for row in rows],
            inputs=[list(row.inputs().keys()) for row in rows],
        )


def _score(score: object) -> object:
    return dict(score.items()) if isinstance(score, dspy.Prediction) else score


def get_weather(city: str) -> str:
    """Get the current weather for a city."""
    if city == "Nowhere":
        message = "no such city"
        named = {"__module__": "builtins", "__traceback__": None}

        # What a Ruby tool's error is in DSPy: named as Ruby's class, with no traceback to show the model.
        raise cast("type[RubyError]", type("ArgumentError", (RubyError,), named))(message)

    return f"Sunny in {city}"


def search_docs(
    query: str,
    limit: int = 3,
    tags: list[str] = [],  # noqa: B006 - a default as a user writes it, never changed here.
    boost: float = 1.5,
    weights: dict[str, int] = {},  # noqa: B006 - as above.
) -> dict[str, object]:
    """Search the docs; returns the top passages, as many as the limit."""
    return {"passages": [f"{query} {n}" for n in range(limit)], "tags": tags, "boost": boost, "weights": weights}


def book_room(
    name: str,
    nights: int,
    smoking: bool = False,  # noqa: FBT001, FBT002 - a tool's flag, as the model passes it.
    note: Optional[str] = None,  # noqa: UP045 - the form DSPy parses Ruby's Optional[...] into.
    kind: Literal["single", "double"] = "single",
) -> dict[str, object]:
    """Book a hotel room.

    Use it once the guest has confirmed."""  # noqa: D209 - the raw text Ruby's description gives, closing quotes included.
    return {"booked": name, "nights": nights, "smoking": smoking, "note": note, "kind": kind}


def what_time() -> str:
    """Tell the time now."""
    return "noon"


# Hinted Any, which DSPy reads exactly as no hint, as Ruby's untyped argument is.
def untyped(first: Any, second: Any = 2) -> list[object]:  # noqa: ANN401 - an argument of any type, as the model passes it.
    """Echo what it is given."""
    return [first, second]


def passages() -> list[str]:
    """Give the passages."""
    return ["The Moon's pull raises the sea.", "Most coasts see two tides a day."]


def facts() -> dict[str, object]:
    """Give the facts."""
    return {"tides": 2, "cause": "the Moon"}


def count() -> int:
    """Count the tides."""
    return 2


def ask_expert(topic: str) -> str:
    """Ask an expert about a topic."""
    return str(dspy.Predict("topic -> briefing")(topic=topic).briefing)


def look_up(query: str) -> dspy.Prediction:
    """Look a query up."""
    return dspy.Prediction(found=query, sources=2)


FIVE: Final[list[Callable[..., object]]] = [get_weather, search_docs, book_room, what_time, untyped]


def _search_required(
    query: str,
    limit: int,
    tags: list[str],
    boost: float,
    weights: dict[str, int],
) -> dict[str, object]:
    return search_docs(query, limit, tags, boost, weights)


def _search_float(
    query: str,
    limit: float = 3,
    tags: list[str] = [],  # noqa: B006 - as search_docs's.
    boost: float = 1.5,
    weights: dict[str, int] = {},  # noqa: B006 - as above.
) -> dict[str, object]:
    return search_docs(query, int(limit), tags, boost, weights)


def _search_reordered(
    limit: int = 3,
    tags: list[str] = [],  # noqa: B006 - as search_docs's.
    boost: float = 1.5,
    weights: dict[str, int] = {},  # noqa: B006 - as above.
    *,
    query: str,
) -> dict[str, object]:
    return search_docs(query, limit, tags, boost, weights)


def _book_cleaned(**fields: Any) -> dict[str, object]:  # noqa: ANN401 - book_room's own arguments, passed on.
    return book_room(**fields)


def _like(function: Callable[..., object], model: Callable[..., object], **changes: object) -> Callable[..., object]:
    # A control's tool: named and described as the tool it replaces, with `changes` made to it.
    function.__name__ = model.__name__
    function.__doc__ = model.__doc__

    for name, value in changes.items():
        setattr(function, name, value)

    return function


def _five(*replaced: Callable[..., object]) -> list[Callable[..., object]]:
    # The five tools, each control's tool in place of the one of its name.
    names = {each.__name__: each for each in replaced}

    return [names.get(each.__name__, each) for each in FIVE]


class _Reshaped(dspy.Signature):
    """Answer from the weather.
    - be brief
    - say when it is unknown"""  # noqa: D205, D209, D400, D415 - a raw text cleandoc reshapes, as Ruby's case gives it.

    question: str = dspy.InputField()
    answer: str = dspy.OutputField()


class _Agent(dspy.Module):
    def __init__(self) -> None:
        super().__init__()
        self.agent = dspy.ReAct("question -> answer", tools=[get_weather], max_iters=3)

    def forward(self, question: str) -> dspy.Prediction:
        return self.agent(question=question)


class _Rollout(dspy.Module):
    """The program it holds, called under a copy of the LM in force, as DSPy's own retries copy it."""

    def __init__(self, program: dspy.Module, **changes: object) -> None:
        super().__init__()
        self.program = program
        self.changes = {"rollout_id": 1, "temperature": 1.0, **changes}

    def forward(self, **inputs: object) -> dspy.Prediction:
        """Call the program under the LM in force, copied with a rollout, a temperature and any other changes."""
        lm = cast("dspy.BaseLM", dspy.settings.lm)

        with dspy.context(lm=lm.copy(**self.changes)):
            return self.program(**inputs)


def _react(tools: list[Callable[..., object]], max_iters: int = 3) -> dspy.ReAct:
    return dspy.ReAct("question -> answer", tools=tools, max_iters=max_iters)


def _on_leaf(text: str) -> dspy.Module:
    react = dspy.ReAct("question -> answer", tools=[get_weather], max_iters=3)

    react.react.signature = react.react.signature.with_instructions(text)

    return react


def _exact(example: dspy.Example, prediction: dspy.Prediction) -> bool:
    return bool(example.answer == prediction.answer)


def _raising(example: dspy.Example, prediction: dspy.Prediction) -> int:
    del prediction

    if example.answer == "Rome":
        message = "no verdict"

        raise ValueError(message)

    return 1


def _always_raising(example: dspy.Example, prediction: dspy.Prediction) -> int:
    del example, prediction
    message = "no verdict"

    raise ValueError(message)


def _feedback(example: dspy.Example, prediction: dspy.Prediction) -> dspy.Prediction:
    del example, prediction

    return dspy.Prediction(score=0.5, feedback="half right")


def _judged(example: dspy.Example, prediction: dspy.Prediction) -> bool:
    verdict = dspy.Predict("question, answer -> verdict")(question=example.question, answer=prediction.answer)

    return bool(verdict.verdict == "yes")


def _overridden(metric: Peak, overrides: dict[str, object]) -> dspy.Module:
    options: dict[str, object] = {"num_threads": 8}

    return _Evaluated(dspy.ChainOfThought("question -> answer"), CAPITALS, metric, options, overrides, saved=True)


def _first_two(program: dspy.Module, metric: Callable[..., object], **options: object) -> dspy.Module:
    return _Evaluated(program, CAPITALS[:2], metric, options)


def main() -> None:
    """Answer each case on stdin with its outcomes and DSPy's warnings, one line each, on stdout."""
    for name, value in LITELLM_OFFLINE.items():
        os.environ.setdefault(name, value)

    # DSPy's warnings are kept for the controls to check, never printed.
    logged = BufferingHandler(capacity=sys.maxsize)

    dspy.disable_logging()
    logging.getLogger("dspy").addHandler(logged)

    # Nor is optuna's notice of the experimental sampler option MIPROv2 sets (mipro_optimizer_v2.py:658).
    filterwarnings("ignore", category=ExperimentalWarning)

    # Nor its log of each trial, which only MIPROv2 quiets (mipro_optimizer_v2.py:523).
    optuna.logging.disable_default_handler()

    for line in sys.stdin:
        case = cast("Case", json.loads(line))

        logged.flush()

        # Where MIPROv2's program-aware proposer reads a program's source (dspy/propose/grounded_proposer.py:286).
        setattr(grounded_proposer, "get_dspy_source_code", partial(_source, case["source"]))  # noqa: B010 - a function.

        # Where SIMBA's rule strategy reads a program's class source (dspy/teleprompt/simba_utils.py:144).
        setattr(simba_utils, "inspect", types.SimpleNamespace(getsource=partial(_class_source, case["source"])))  # noqa: B010 - an import.

        with ThreadPoolExecutor(THREADS) as pool:
            outcomes = list(pool.map(partial(_outcome, case), case["runs"]))

        warnings = sorted(record.getMessage() for record in logged.buffer if record.levelno >= logging.WARNING)

        sys.stdout.write(json.dumps({"outcomes": outcomes, "warnings": warnings}) + "\n")
        sys.stdout.flush()


def _outcome(case: Case, run: Run) -> dict[str, Json]:
    program = REFERENCES[case["reference"]](run.get("texts", {}))
    instructions: dict[str, Json] = {
        name: predictor.signature.__doc__ for name, predictor in program.named_predictors()
    }
    adapter = case["adapter"]
    settings: dict[str, object] = {"lm": _lm(case["lm"])}

    if adapter is not None:
        settings["adapter"] = ADAPTERS[adapter["kind"]](**adapter["options"])

    with dspy.context(**settings):
        try:
            prediction = program(**run["inputs"])
        except Exception as error:  # noqa: BLE001 - a failure is an outcome too, compared by its class.
            return {"error": type(error).__name__, "instructions": instructions}

    outputs = cast("dict[str, Json]", json.loads(json.dumps(dict(prediction.items()), default=_dumped)))

    return {"outputs": outputs, "instructions": instructions}


# As the gem carries a value: a Reasoning as its text, a medium as its fields, any other pydantic one as its JSON dump.
def _dumped(value: object) -> object:
    if isinstance(value, dspy.Reasoning):
        return value.content

    if isinstance(value, pydantic.BaseModel):
        carried = _carried(value)

        return carried.model_dump(mode="json") if isinstance(carried, pydantic.BaseModel) else carried

    return str(value)


# A copy holding each Prediction in `value` by its fields and each medium by its round-trip ones, as the gem carries it.
def _carried(value: object) -> object:
    match value:
        case dspy.Prediction():
            return _carried(dict(value.items(include_dspy=True)))
        case dspy.Image() | dspy.Audio() | dspy.File():
            return value.model_dump(mode="json", round_trip=True)
        case pydantic.BaseModel():
            return value.model_copy(update={name: _carried(getattr(value, name)) for name in type(value).model_fields})
        case list():
            return [_carried(each) for each in cast("list[object]", value)]
        case dict():
            return {key: _carried(each) for key, each in cast("dict[object, object]", value).items()}
        case _:
            return value


def _lm(case: LMCase | DummyLMCase) -> dspy.BaseLM:
    if "answers" in case:
        return _dummy(case)

    options: dict[str, object] = dict(case["options"])

    if "api_key_env" in case:
        options["api_key"] = os.environ[case["api_key_env"]]

    if "prompt_cache" in options:
        options["prompt_cache"] = CacheConfig(**cast("dict[str, Any]", options["prompt_cache"]))

    return dspy.LM(case["model"], **options)


def _dummy(case: DummyLMCase) -> DummyLM:
    adapter = case.get("adapter")

    return DummyLM(
        case["answers"],
        follow_examples=case.get("follow_examples", False),
        reasoning=case.get("reasoning", False),
        adapter=None if adapter is None else ADAPTERS[adapter["kind"]](**adapter["options"]),
    )


# GEPA's own path for a candidate's texts: each named predictor's signature, rebuilt with the raw text, last.
def _gepa(program: dspy.Module, texts: Texts) -> dspy.Module:
    if not texts:
        return program

    return DspyAdapter(student_module=program, metric_fn=lambda *_: 0.0, feedback_map={}).build_program(texts)


# Set on the leaf, as an optimizer sets them.
def _with_demos[P: dspy.Predict | dspy.ChainOfThought](program: P, demos: list[dspy.Example]) -> P:
    leaf = program if isinstance(program, dspy.Predict) else program.predict

    leaf.demos = [*demos]

    return program


# Set on the leaf as DSPy's tutorial sets them: urgent past 0.8 by its criteria, category asked in words.
def _triage(
    program: dspy.Predict | dspy.ChainOfThought,
    *,
    threshold: bool = True,
    criteria: bool = True,
) -> dspy.Module:
    leaf = program if isinstance(program, dspy.Predict) else program.predict

    leaf.fields["urgent"] = {"threshold": 0.8} if threshold else {}
    leaf.fields["category"] = {"instructions": "Which team owns it?"}

    if criteria:
        leaf.set_criteria("urgent", {"true": "Nobody can use the site.", "false": "Someone can still work."})

    return program


# Triage by declared types, as DSPy's page declares them; the Choice's labels given at run time.
def _declared(
    *,
    arrow: bool = True,
    structured: bool = True,
    labels: tuple[str, ...] = ("billing", "technical"),
) -> dspy.Module:
    urgent = cast("Any", Noul)[(True, "Blocked -> page someone" if arrow else "Blocked"), (False, "Usable")]
    major: object = {"what": "Major", "examples": ["Cannot log in"]} if structured else "Major"
    severity = cast("Any", Score)["Minor", major, "Critical"]
    category = cast("Any", Choice)[tuple((label, f"{label.capitalize()} team") for label in labels)]
    signature = dspy.make_signature(
        {
            "ticket": (str, dspy.InputField()),
            "urgent": (urgent, dspy.OutputField(desc="Blocked?")),
            "severity": (severity, dspy.OutputField(desc="How bad?")),
            "category": (category, dspy.OutputField(desc="Which team?")),
        },
    )

    return dspy.Predict(signature)


def _described_as_none(texts: Texts) -> dspy.Module:
    signature = _Described.with_updated_fields("category", desc=None)

    return _gepa(dspy.Predict(signature), texts)


REFERENCES: Final[dict[str, Callable[[Texts], dspy.Module]]] = {
    "order": lambda texts: _gepa(dspy.Predict(_Order), texts),
    "records.normalize": lambda _: _ContactedPredict(_Normalize),
    "records.normalize.int": lambda _: _WholePredict(_Normalize),
    "records.quote": lambda _: _react([quote_fare]),
    "records.quote.int": lambda _: _react([_like(_quote_fare_whole, quote_fare)]),
    "order.swapped": lambda texts: _gepa(dspy.Predict(_OrderSwapped), texts),
    "descriptions": lambda texts: _gepa(dspy.Predict(_Described), texts),
    "descriptions.none_as_text": _described_as_none,
    "types": lambda texts: _gepa(dspy.Predict(_Typed), texts),
    "types.loose": lambda texts: _gepa(dspy.Predict(_TypedLoose), texts),
    "instructions_none": lambda texts: _gepa(dspy.Predict("question -> answer"), texts),
    "instructions_given": lambda texts: _gepa(dspy.Predict(_Given), texts),
    "instructions_given.default": lambda texts: _gepa(dspy.Predict("question -> answer"), texts),
    "instructions_default_back": lambda texts: _gepa(_Single(), texts),
    "instructions_reshaped": lambda texts: _gepa(_Both(), texts),
    "instructions_reshaped.first": lambda texts: _Both(first=texts),
    "chain_of_thought": lambda texts: _gepa(dspy.ChainOfThought("question -> answer"), texts),
    "chain_of_thought.predict": lambda texts: _gepa(dspy.Predict("question -> answer"), texts),
    "chain_of_thought_written": lambda texts: _gepa(
        dspy.ChainOfThought("question -> answer", rationale_field_type=str),
        texts,
    ),
    "chain_of_thought_written.default": lambda texts: _gepa(dspy.ChainOfThought("question -> answer"), texts),
    "decisions": lambda _: _triage(dspy.Predict(_Triage)),
    "decisions.threshold": lambda _: _triage(dspy.Predict(_Triage), threshold=False),
    "decisions.criteria": lambda _: _triage(dspy.Predict(_Triage), criteria=False),
    "decisions.chain_of_thought": lambda _: _triage(dspy.ChainOfThought(_Triage)),
    "decisions.declared": lambda _: _declared(),
    "decisions.declared.arrowless": lambda _: _declared(arrow=False),
    "decisions.declared.flat": lambda _: _declared(structured=False),
    "decisions.declared.reordered": lambda _: _declared(labels=("technical", "billing")),
    "decisions.re_anchor": lambda _: _Compiled(
        _Desk(),
        ReAnchor(metric=_urgent, require_cache=False),
        trainset=TICKETS,
    ),
    "decisions.re_anchor.uncriteria": lambda _: _Compiled(
        _Desk(criteria=False),
        ReAnchor(metric=_urgent, require_cache=False),
        trainset=TICKETS,
    ),
    "history": lambda _: _ThreadedPredict(_Conversation),
    "history.chain_of_thought": lambda _: _ThreadedChainOfThought(_Conversation),
    "media": lambda _: _Viewing(),
    "media.as_text": lambda _: _Viewing(as_text=True),
    "media.followed": lambda _: _Shelving(_like(_shelf_noted, shelf), follow=True),
    "history.react": lambda _: _ThreadedReAct(_Conversation, tools=[get_weather], max_iters=3),
    "adapter": lambda texts: _gepa(dspy.Predict("question -> answer"), texts),
    "providers": lambda texts: _gepa(dspy.Predict("question -> answer"), texts),
    "lm_options": lambda texts: _gepa(dspy.Predict("question -> answer"), texts),
    "predictor_config": lambda texts: _gepa(dspy.Predict("question -> answer", temperature=0.3, max_tokens=400), texts),
    "values": lambda texts: _gepa(dspy.Predict(_Values), texts),
    "demos.predict": lambda texts: _gepa(_with_demos(dspy.Predict(_QA), DEMOS), texts),
    "demos.chain_of_thought": lambda texts: _gepa(_with_demos(dspy.ChainOfThought(_QA), DEMOS), texts),
    "demos.reordered": lambda texts: _gepa(_with_demos(dspy.Predict(_QA), DEMOS[::-1]), texts),
    "demos.joined": lambda texts: _gepa(_with_demos(dspy.Predict(_QA), JOINED), texts),
    "demos.dropped": lambda texts: _gepa(_with_demos(dspy.Predict(_QA), DEMOS[:-1]), texts),
    "program": lambda texts: _gepa(_TwoStep(), texts),
    "threads": lambda texts: _gepa(_Single(), texts),
    "evaluate.overridden": lambda _: _overridden(Peak(), {"num_threads": 4}),
    "evaluate.renamed": lambda _: _overridden(Crowd(), {"num_threads": 4}),
    "evaluate.dropped": lambda _: _overridden(Peak(), {}),
    "evaluate.semantic_f1": lambda _: _Evaluated(dspy.Predict("question -> response"), RESPONSES, SemanticF1()),
    "evaluate.raising": lambda _: _first_two(dspy.Predict("question -> answer"), _raising, failure_score=0.25),
    "evaluate.max_errors": lambda _: _first_two(
        dspy.Predict("question -> answer"),
        _always_raising,
        num_threads=1,
        max_errors=1,
    ),
    "evaluate.feedback": lambda _: _first_two(dspy.Predict("question -> answer"), _feedback),
    "evaluate.judge": lambda _: _first_two(_Single(), _judged),
    "evaluate.module": lambda _: _first_two(_TwoStep(), _exact),
    "evaluate.react": lambda _: _first_two(_react([get_weather]), _exact),
    "evaluate.pictured": lambda _: _first_two(_Shelving(), _pictured),
    "evaluate.pictured.fields": lambda _: _first_two(_Shelving(_like(_shelf_fields, shelf)), _pictured),
    "evaluate.dummy": lambda _: _Evaluated(dspy.Predict("question -> answer"), CAPITALS, _exact, {"num_threads": 4}),
    "react.five": lambda texts: _gepa(_react(FIVE), texts),
    "react.five.required": lambda texts: _gepa(_react(_five(_like(_search_required, search_docs))), texts),
    "react.five.float": lambda texts: _gepa(_react(_five(_like(_search_float, search_docs))), texts),
    "react.five.reordered": lambda texts: _gepa(_react(_five(_like(_search_reordered, search_docs))), texts),
    "react.five.cleaned": lambda texts: _gepa(
        _react(
            _five(
                _like(
                    _book_cleaned,
                    book_room,
                    __doc__=inspect.cleandoc(book_room.__doc__ or ""),
                    __signature__=inspect.signature(book_room),
                    __annotations__=book_room.__annotations__,
                ),
            ),
        ),
        texts,
    ),
    "react.reshaped": lambda texts: _gepa(dspy.ReAct(_Reshaped, tools=[get_weather], max_iters=3), texts),
    "react.reshaped.leaf": lambda _: _on_leaf(cast("str", _Reshaped.__doc__)),
    "react.values": lambda texts: _gepa(_react([passages, facts, count]), texts),
    "react.raising": lambda texts: _gepa(_react([get_weather]), texts),
    "react.forced": lambda texts: _gepa(_react([get_weather], max_iters=1), texts),
    "react.module": lambda texts: _gepa(_Agent(), texts),
    "react.nested": lambda texts: _gepa(_react([ask_expert]), texts),
    "react.predicting": lambda texts: _gepa(_react([look_up]), texts),
    "rollout.predict": lambda _: _Rollout(dspy.Predict("question -> answer")),
    "rollout.chain_of_thought": lambda _: _Rollout(dspy.ChainOfThought("question -> answer")),
    "rollout.react": lambda _: _Rollout(_react([get_weather])),
    "rollout.program": lambda _: _Rollout(_TwoStep()),
    "rollout.prompt_cache": lambda _: _Rollout(dspy.Predict("question -> answer"), prompt_cache=CacheConfig()),
    "generation.prompt": lambda _: _Generating(),
    "generation.options": lambda _: _Generating({"temperature": 0.5, "max_tokens": 50, "stop": ["\n\n"]}),
    "generation.options.dropped": lambda _: _Generating({"max_tokens": 50, "stop": ["\n\n"]}),
    "generation.candidates": lambda _: _Generating({"n": 2}),
    "generation.candidates.one": lambda _: _Generating(),
    "generation.prompt_cache": lambda _: _Generating({"prompt_cache": CacheConfig(prefix="history")}),
    "generation.module": lambda texts: _gepa(_Outlined(), texts),
    "cost_details": lambda texts: _gepa(_Priced(), texts),
    "cost_details.cost": lambda texts: _gepa(_Priced("cost"), texts),
    "data.drawn": lambda _: _Drawn(),
    "data.drawn.seed": lambda _: _Drawn(seed=1),
    "data.csv": lambda _: _FromCsv(),
    "data.csv.fields": lambda _: _FromCsv(fields=["ticket", "category"]),
    "optimizers.labeled_few_shot": lambda _: _Compiled(_TwoStep(), dspy.LabeledFewShot(k=2)),
    "optimizers.labeled_few_shot.first": lambda _: _Compiled(_TwoStep(), dspy.LabeledFewShot(k=2), {"sample": False}),
    "optimizers.labeled_few_shot.none": lambda _: _Compiled(_TwoStep(), dspy.LabeledFewShot(k=0)),
    "optimizers.bootstrap_few_shot": lambda _: _bootstrapped(_traced),
    "optimizers.bootstrap_few_shot.untraced": lambda _: _bootstrapped(_untraced),
    "optimizers.bootstrap_few_shot.marked": lambda _: _bootstrapped(_traced, marked=True),
    "optimizers.bootstrap_few_shot.owned": lambda _: _Owned(),
    "optimizers.bootstrap_few_shot.kept": lambda _: _Owned(kept=True),
    "optimizers.bootstrap_few_shot.dropped": lambda _: _Owned(given_back=False),
    "optimizers.bootstrap_few_shot.looped": lambda _: _Compiled(
        _Looped(),
        dspy.BootstrapFewShot(metric=_ended, max_labeled_demos=0),
        trainset=LABELED[:1],
    ),
    "optimizers.gepa": lambda _: _evolved(),
    "optimizers.gepa.seeded": lambda _: _evolved(seed=1),
    "optimizers.gepa.pictured": lambda _: _evolved_pictured(),
    "optimizers.mipro_v2": lambda _: _proposed(),
    "optimizers.mipro_v2.unaware": lambda _: _proposed(aware=False),
    "optimizers.bootstrap_few_shot_with_optuna": lambda _: _picked(),
    "optimizers.simba": lambda _: _reflected(_Stepped(), _noted, trainset=TAUGHT),
    "optimizers.simba.agent": lambda _: _reflected(_Agent()),
    "optimizers.bootstrap_few_shot_with_random_search": lambda _: _searched(),
    "state.saved": lambda _: _saved(),
    "state.saved.prefix": lambda _: _saved(prefix=True),
    "state.saved.unloaded": lambda _: _saved(loads=False),
    "state.saved.marked": lambda _: _saved(marked=True),
    "state.stored": lambda _: _Stored(),
    "state.stored.fields": lambda _: _Stored(_like(_shelf_fields, shelf)),
}


if __name__ == "__main__":
    main()
