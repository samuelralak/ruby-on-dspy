"""Descriptions into DSPy's own objects: a fresh predictor and DummyLM for every call, and a table of built LMs."""

import functools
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
from dspy_rb.wire.shapes import LM, Adapter, DummyLM, Example, Field, Part, Predictor, RubyProgram, Values

# A new lm15 LM opens a new connection for every call, so built LMs are kept.
KEPT_LMS: Final = 64

# DSPy's own name for a program itself, as a compiled module's path names it (primitives/base_module.py:47-48).
ROOT: Final = "self"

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

    apply(built.leaf, description.instructions, description.demos)

    if description.compiled:
        built.module._compiled = True  # noqa: SLF001 - DSPy's own mark, which its optimizers set and read.

    return built


def apply(leaf: dspy.Predict, instructions: str | None, demos: list[Example] | None) -> None:
    """Set the instructions and demos given on the Predict that makes a predictor's calls, where optimizers set them."""
    if instructions is not None:
        # Applied last: a signature rebuild after them would reshape the raw text (dspy/signatures/signature.py:225).
        leaf.signature = leaf.signature.with_instructions(instructions)

    # Every call reads its demos from the leaf (dspy/predict/predict.py:156).
    if demos is not None:
        leaf.demos = [conversion.example(each) for each in demos]


def program(description: Predictor | RubyProgram, ruby: Ruby) -> dspy.Module:
    """DSPy's own predictor for a description, or the stand-in that calls a Ruby program back, holding its parts."""
    match description:
        case Predictor():
            return predictor(description, ruby).module
        case RubyProgram():
            return _holding(standins.program(description.ruby, ruby), description, ruby)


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


def lm(description: LM) -> dspy.LM:
    """DSPy's own LM for `description`, built anew, its key read from the variable api_key_env names."""
    options: dict[str, object] = dict(description.options)

    if description.api_key_env is not None:
        key = os.environ.get(description.api_key_env)

        if key is None:
            reason = f"{description.api_key_env}, which api_key_env names, is not set"

            raise RefusedError(reason)

        options["api_key"] = key

    return dspy.LM(description.model, **options)


@dataclass
class LMTable:
    """Built LMs by their description's digest, the least recently used dropped first."""

    _built: OrderedDict[str, dspy.LM] = field(init=False, default_factory=OrderedDict[str, dspy.LM])
    _lock: threading.Lock = field(init=False, default_factory=threading.Lock)

    def get(self, description: LM) -> dspy.LM:
        """Give the LM `description` names, built once and kept."""
        key = hashlib.sha256(json.dumps(dump(description), sort_keys=True).encode()).hexdigest()

        with self._lock:
            kept = self._built.pop(key, None)

            if kept is None:
                kept = lm(description)

            self._built[key] = kept

            if len(self._built) > KEPT_LMS:
                self._built.popitem(last=False)

            return kept


# Each part at its path, under a module for each of Ruby's, so DSPy names them as Ruby does (base_module.py:24-68).
def _holding(made: dspy.Module, description: RubyProgram, ruby: Ruby) -> dspy.Module:
    modules = {"": made}

    for part in description.parts or []:
        within, _, name = part.path.rpartition(".")

        _hold(_module(modules, within), name, _part(made, part, ruby), part.path)

    for path in description.compiled or []:
        marked = _module(modules, "" if path == ROOT else path)

        marked._compiled = True  # noqa: SLF001 - DSPy's own mark, which keeps a sub-module frozen.

    return made


# The module at `path`, made under the module holding it the first time a path reaches it.
def _module(modules: dict[str, dspy.Module], path: str) -> dspy.Module:
    held = modules.get(path)

    if held is None:
        within, _, name = path.rpartition(".")
        held = dspy.Module()

        _hold(_module(modules, within), name, held, path)
        modules[path] = held

    return held


def _part(made: dspy.Module, part: Part, ruby: Ruby) -> object:
    match part:
        case Part(predictor=Predictor() as described, same=None):
            return predictor(described, ruby).module
        case Part(predictor=None, same=str() as same):
            # The one object, as DSPy holds a predictor at two paths, naming it at the first (base_module.py:37-39).
            return functools.reduce(getattr, same.split("."), made)
        case _:
            reason = f"the part at {part.path} gives both a predictor and the path it shares, or neither"

            raise RefusedError(reason)


# Ruby keeps a variable apart from a method of its name; in Python, it would hide what DSPy's module holds.
def _hold(module: dspy.Module, name: str, held: object, path: str) -> None:
    if hasattr(module, name):
        reason = f"a Ruby program's {path} would hide DSPy's own {name}: name the variable otherwise"

        raise RefusedError(reason)

    setattr(module, name, held)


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


# A list as DSPy's iterator of one, each answer asked of Ruby; texts' as DSPy finds them.
def _answers(
    answers: list[Values] | dict[str, Values],
    ruby: Ruby,
) -> list[dict[str, object]] | dict[str, dict[str, object]]:
    if isinstance(answers, list):
        # DSPy declares a list but reads answers with next (utils/dummies.py:80-82), so an iterator may stand in.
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
