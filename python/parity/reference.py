"""DSPy written by hand in Python for each parity case, its texts applied as GEPA applies a candidate.

`python reference.py` reads one case a line on stdin and writes that case's outcomes, and the warnings DSPy logged
running it, a line on stdout.
"""

import json
import logging
import os
import sys
import tempfile
import threading
import time
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from functools import partial
from logging.handlers import BufferingHandler
from pathlib import Path
from typing import Final, Literal, NotRequired, TypedDict, cast

import dspy
from dspy.evaluate import SemanticF1
from dspy.teleprompt.gepa.gepa_utils import DspyAdapter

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


class LMCase(TypedDict):
    """An LM as the case gives it: the model, DSPy's options, and the variable naming its key."""

    model: str
    options: dict[str, Json]
    api_key_env: NotRequired[str]


class AdapterCase(TypedDict):
    """An adapter as the case gives it."""

    kind: Literal["chat", "json", "xml"]
    options: dict[str, Json]


class Run(TypedDict):
    """One call: its inputs, and the texts applied to the program first."""

    inputs: dict[str, Json]
    texts: NotRequired[Texts]


class Case(TypedDict):
    """One line on stdin: the reference to build, and how to run it."""

    reference: str
    lm: LMCase
    adapter: AdapterCase | None
    runs: list[Run]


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


class _QA(dspy.Signature):
    question: str = dspy.InputField()
    context: list[str] = dspy.InputField()
    answer: str = dspy.OutputField()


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


class _TwoStep(dspy.Module):
    def __init__(self) -> None:
        super().__init__()
        self.generate_query = dspy.Predict(_Query)
        self.answer = dspy.ChainOfThought(_Answer)

    def forward(self, question: str) -> dspy.Prediction:
        query = self.generate_query(question=question).query

        return self.answer(question=question, passages=PASSAGES.get(query, []))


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


def _score(score: object) -> object:
    return dict(score.items()) if isinstance(score, dspy.Prediction) else score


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

    for line in sys.stdin:
        case = cast("Case", json.loads(line))

        logged.flush()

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

    outputs = cast("dict[str, Json]", json.loads(json.dumps(dict(prediction.items()), default=str)))

    return {"outputs": outputs, "instructions": instructions}


def _lm(case: LMCase) -> dspy.LM:
    options = dict(case["options"])

    if "api_key_env" in case:
        options["api_key"] = os.environ[case["api_key_env"]]

    return dspy.LM(case["model"], **options)


# GEPA's own path for a candidate's texts: each named predictor's signature, rebuilt with the raw text, last.
def _gepa(program: dspy.Module, texts: Texts) -> dspy.Module:
    if not texts:
        return program

    return DspyAdapter(student_module=program, metric_fn=lambda *_: 0.0, feedback_map={}).build_program(texts)


# Set on the leaf, as an optimizer sets them.
def _with_demos[P: dspy.Predict | dspy.ChainOfThought](program: P, demos: list[dspy.Example]) -> P:
    leaf = program if isinstance(program, dspy.Predict) else program.predict

    leaf.demos = demos

    return program


def _described_as_none(texts: Texts) -> dspy.Module:
    signature = _Described.with_updated_fields("category", desc=None)

    return _gepa(dspy.Predict(signature), texts)


REFERENCES: Final[dict[str, Callable[[Texts], dspy.Module]]] = {
    "order": lambda texts: _gepa(dspy.Predict(_Order), texts),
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
    "adapter": lambda texts: _gepa(dspy.Predict("question -> answer"), texts),
    "providers": lambda texts: _gepa(dspy.Predict("question -> answer"), texts),
    "lm_options": lambda texts: _gepa(dspy.Predict("question -> answer"), texts),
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
}


if __name__ == "__main__":
    main()
