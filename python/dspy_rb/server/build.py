"""Descriptions into DSPy's own objects: a fresh predictor and DummyLM for every call, and a table of built LMs."""

import hashlib
import json
import os
import threading
from collections import OrderedDict
from dataclasses import dataclass, field
from typing import Final, assert_never, cast

import dspy
from dspy.utils import dummies

from dspy_rb.server import conversion, standins
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire.lines import RefusedError, dump
from dspy_rb.wire.shapes import LM, Adapter, DummyLM, Field, Predictor, Values

# A new lm15 LM opens a new connection for every call, so built LMs are kept.
KEPT_LMS: Final = 64

ADAPTERS: Final[dict[str, type[dspy.Adapter]]] = {
    "chat": dspy.ChatAdapter,
    "json": dspy.JSONAdapter,
    "xml": dspy.XMLAdapter,
}


@dataclass(frozen=True)
class Built:
    """A DSPy predictor and its leaf Predict, which holds the instructions and makes the model call."""

    module: dspy.Module
    leaf: dspy.Predict


def predictor(description: Predictor, ruby: Ruby) -> Built:
    """DSPy's own predictor for `description`, its instructions applied last and its demos set, on the leaf."""
    built = _kind(description, _signature(description.fields), ruby)

    if description.instructions is not None:
        # Applied earlier, as GEPA applies them, a signature rebuild would reshape the raw text
        # (dspy/signatures/signature.py:225).
        built.leaf.signature = built.leaf.signature.with_instructions(description.instructions)

    # Every call reads its demos from the leaf (dspy/predict/predict.py:156), where every optimizer sets them.
    if description.demos is not None:
        built.leaf.demos = [conversion.example(each) for each in description.demos]

    return built


def adapter(description: Adapter) -> dspy.Adapter:
    """DSPy's own adapter of `description`'s kind, its options passed whole for DSPy to check."""
    return ADAPTERS[description.kind](**description.options)


def dummy_lm(description: DummyLM, ruby: Ruby) -> dummies.DummyLM:
    """DSPy's own DummyLM for `description`, with the options given: a list's answers each asked of Ruby in turn."""
    flags = {"follow_examples": description.follow_examples, "reasoning": description.reasoning}
    given = {name: flag for name, flag in flags.items() if flag is not None}

    return dummies.DummyLM(
        _answers(description.answers, ruby),
        adapter=None if description.adapter is None else adapter(description.adapter),
        **given,
    )


@dataclass
class LMTable:
    """Built LMs by their description's digest, the least recently used dropped first."""

    _built: OrderedDict[str, dspy.LM] = field(init=False, default_factory=OrderedDict[str, dspy.LM])
    _lock: threading.Lock = field(init=False, default_factory=threading.Lock)

    def get(self, description: LM) -> dspy.LM:
        """Give the LM `description` names, built once and kept."""
        key = hashlib.sha256(json.dumps(dump(description), sort_keys=True).encode()).hexdigest()

        with self._lock:
            lm = self._built.pop(key, None)

            if lm is None:
                lm = _lm(description)

            self._built[key] = lm

            if len(self._built) > KEPT_LMS:
                self._built.popitem(last=False)

            return lm


def _kind(description: Predictor, signature: type[dspy.Signature], ruby: Ruby) -> Built:
    _refuse_strays(description)

    match description.kind:
        case "predict":
            leaf = dspy.Predict(signature)

            return Built(module=leaf, leaf=leaf)
        case "chain_of_thought":
            written = str if description.reasoning == "written" else None
            module = dspy.ChainOfThought(signature, rationale_field_type=written)

            return Built(module=module, leaf=module.predict)
        case "react":
            # The signature's own text goes in first, since ReAct writes it into its own (predict/react.py:127-135).
            task = signature if description.task is None else signature.with_instructions(description.task)
            tools = [standins.tool(each, ruby) for each in description.tools or []]
            turns = {} if description.max_iters is None else {"max_iters": description.max_iters}
            react = dspy.ReAct(task, tools=tools, **turns)

            return Built(module=react, leaf=react.react)

    assert_never(description.kind)


# Each key only one kind takes, refused on any other, which DSPy would build without it.
def _refuse_strays(description: Predictor) -> None:
    owned = {
        "reasoning": ("chain_of_thought", description.reasoning),
        "tools": ("react", description.tools),
        "max_iters": ("react", description.max_iters),
        "task": ("react", description.task),
    }
    strays = [key for key, (kind, given) in owned.items() if given is not None and kind != description.kind]

    if strays:
        reason = f"a {description.kind} takes no {', '.join(strays)}: those are another kind's"

        raise RefusedError(reason)


def _lm(description: LM) -> dspy.LM:
    options: dict[str, object] = dict(description.options)

    if description.api_key_env is not None:
        key = os.environ.get(description.api_key_env)

        if key is None:
            reason = f"{description.api_key_env}, which api_key_env names, is not set"

            raise RefusedError(reason)

        options["api_key"] = key

    return dspy.LM(description.model, **options)


# A list as DSPy's iterator of one, each answer asked of Ruby; texts' as DSPy finds them.
def _answers(
    answers: list[Values] | dict[str, Values],
    ruby: Ruby,
) -> list[dict[str, object]] | dict[str, dict[str, object]]:
    if isinstance(answers, list):
        # DSPy declares a list, but keeps any other answers as given and reads them with next (utils/dummies.py:80-82,
        # clients/engines/dummy_engine.py:33), so the stand-in for its iterator goes in a list's place.
        return cast("list[dict[str, object]]", standins.Remaining(answers, ruby))

    return {text: dict(fields) for text, fields in answers.items()}


def _signature(fields: list[Field]) -> type[dspy.Signature]:
    inputs = ", ".join(_declared(each) for each in fields if each.role == "input")
    outputs = ", ".join(_declared(each) for each in fields if each.role == "output")
    signature = dspy.make_signature(f"{inputs} -> {outputs}")

    for each in fields:
        # A description only when given: desc=None would show the model the word None.
        if each.desc is not None:
            signature = signature.with_updated_fields(each.name, desc=each.desc)

    return signature


def _declared(declared: Field) -> str:
    return declared.name if declared.type is None else f"{declared.name}: {declared.type}"
