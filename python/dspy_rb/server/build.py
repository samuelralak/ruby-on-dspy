"""Descriptions into DSPy's own objects: a fresh predictor, DummyLM or program stand-in per call, and built LMs."""

import copy
import hashlib
import json
import os
import threading
from collections import OrderedDict
from dataclasses import dataclass, field, replace
from typing import Any, Final, assert_never, cast

import dspy
from dspy.lm15 import CacheConfig
from dspy.utils import dummies

from dspy_rb.server import conversion, standins
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire.lines import RefusedError, dump
from dspy_rb.wire.shapes import LM, Adapter, DummyLM, Example, Field, Part, Predictor, RubyProgram, Values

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


def predictor(description: Predictor, ruby: Ruby, *, keyed: bool = True) -> Built:
    """DSPy's own predictor for `description`, its instructions applied last and its demos and decisions set."""
    built = _kind(description, _signature(description.fields), ruby)

    apply(built.leaf, description.instructions, description.demos, description.decisions)

    # Where DSPy's set_lm and Predict(signature, **config) put them (dspy/predict/predict.py:62-66, 156-159).
    built.leaf.lm = None if description.lm is None else _own_lm(description.lm, ruby, keyed=keyed)
    built.leaf.config = taken(description.config or {})

    if description.compiled:
        built.module._compiled = True  # noqa: SLF001 - DSPy's own mark, which its optimizers set and read.

    return built


def apply(
    leaf: dspy.Predict,
    instructions: str | None,
    demos: list[Example] | None,
    decisions: Values | None,
) -> None:
    """Set the instructions, demos and decisions given on the Predict making the calls, where optimizers set them."""
    if instructions is not None:
        # Applied last: a signature rebuild after them would reshape the raw text (dspy/signatures/signature.py:225).
        leaf.signature = leaf.signature.with_instructions(instructions)

    # Every call reads its demos from the leaf (dspy/predict/predict.py:156).
    if demos is not None:
        leaf.demos = [conversion.example(each) for each in demos]

    # And its decisions, each output's whole (dspy/predict/predict.py:265); a null drops one.
    if decisions is not None:
        merged = {**leaf.fields, **copy.deepcopy(decisions)}

        leaf.fields = {name: entry for name, entry in merged.items() if entry is not None}


def program(description: Predictor | RubyProgram, ruby: Ruby, *, keyed: bool = True) -> dspy.Module:
    """DSPy's own predictor for a description, or the stand-in that calls a Ruby program back, holding its parts."""
    match description:
        case Predictor():
            built = predictor(description, ruby, keyed=keyed).module
        case RubyProgram():
            built = _holding(
                standins.program(description.ruby, ruby, teacher=description.teacher, source=description.source),
                description,
                ruby,
                keyed=keyed,
            )

    # Each leaf named as DSPy names it, which a step of DSPy's trace then carries to a Ruby metric.
    for name, leaf in built.named_predictors():
        setattr(leaf, conversion.NAMED, name)

    return built


def adapter(description: Adapter) -> dspy.Adapter:
    """DSPy's own adapter of `description`'s kind, its options passed whole for DSPy to check."""
    return ADAPTERS[description.kind](**description.options)


def dummy_lm(description: DummyLM, ruby: Ruby, request: int | None) -> dummies.DummyLM:
    """DSPy's own DummyLM for `description`, named by `request`: a list's answers each asked of Ruby in turn."""
    flags = {"follow_examples": description.follow_examples, "reasoning": description.reasoning}
    given = {name: flag for name, flag in flags.items() if flag is not None}

    built = dummies.DummyLM(
        _answers(description.answers, ruby, request),
        adapter=None if description.adapter is None else adapter(description.adapter),
        **given,
    )

    return _copied(built, description)


def taken(options: Values) -> dict[str, object]:
    """Give options as DSPy takes them, a prompt cache's fields as its own CacheConfig (clients/lm.py:226-229)."""
    cache = options.get("prompt_cache")
    cached = {"prompt_cache": CacheConfig(**cast("dict[str, Any]", cache))} if isinstance(cache, dict) else {}

    return {**options, **cached}


def lm(description: LM) -> dspy.LM:
    """DSPy's own LM for `description`, built anew, its key read from the variable api_key_env names."""
    options = taken(description.options)

    if description.api_key_env is not None:
        key = os.environ.get(description.api_key_env)

        if key is None:
            reason = f"{description.api_key_env}, which api_key_env names, is not set"

            raise RefusedError(reason)

        options["api_key"] = key

    return _copied(dspy.LM(description.model, **options), description)


def kwargs(description: LM | DummyLM, ruby: Ruby, request: int) -> Values:
    """DSPy's own lm.kwargs of the LM a call builds from `description`, as JSON; an LM's key is never read for it."""
    built = (
        dummy_lm(description, ruby, request)
        if isinstance(description, DummyLM)
        else lm(replace(description, api_key_env=None))
    )

    return {name: conversion.value(item, f"kwargs.{name}") for name, item in built.kwargs.items()}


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


# Shared by every request, so a predictor's own LM keeps its connection as the LM in force does.
LMS: Final = LMTable()


# Each copy Ruby made, by DSPy's own copy (base_lm.py:317-370), tagged as built; DSPy's copies keep the tag.
def _copied[Model: dspy.BaseLM](built: Model, description: LM | DummyLM) -> Model:
    for options in description.copies or []:
        built = built.copy(**taken(options))

    setattr(built, standins.BUILT, (description, dict(built.kwargs)))

    return built


# A predictor's own LM: an LM kept, as the one in force is; a DummyLM answering whichever request calls it.
def _own_lm(description: LM | DummyLM, ruby: Ruby, *, keyed: bool) -> dspy.BaseLM:
    if isinstance(description, DummyLM):
        return dummy_lm(description, ruby, None)

    if keyed:
        return LMS.get(description)

    # Never called, so its key is never read; tagged as Ruby described it, so a read-back gives that LM again.
    built = lm(replace(description, api_key_env=None))

    setattr(built, standins.BUILT, (description, dict(built.kwargs)))

    return built


# Each part at its path, under a module for each of Ruby's, so DSPy names them as Ruby does (base_module.py:24-68).
def _holding(made: dspy.Module, description: RubyProgram, ruby: Ruby, *, keyed: bool) -> dspy.Module:
    modules = {"": made}
    parts: dict[str, object] = {}

    for part in description.parts or []:
        within, _, name = part.path.rpartition(".")
        held = _part(parts, part, ruby, keyed=keyed)

        if part.predictor is not None:
            _model(held, parts, part.lm_from)

        _hold(_module(modules, within), name, held, part.path)
        parts[part.path] = held

    if description.compiled:
        made._compiled = True  # noqa: SLF001 - DSPy's own mark, which an optimizer sets on what it gives.

    for path in description.compiled_modules or []:
        _module(modules, path)._compiled = True  # noqa: SLF001 - DSPy's own mark, which keeps a sub-module frozen.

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


# The predictor described, else the one object at an earlier path, as DSPy holds one at two (base_module.py:37-39).
def _part(parts: dict[str, object], part: Part, ruby: Ruby, *, keyed: bool) -> object:
    if part.same is None:
        return predictor(cast("Predictor", part.predictor), ruby, keyed=keyed).module

    if part.same not in parts:
        reason = f"a Ruby program's {part.path} is the same as no part before it"

        raise RefusedError(reason)

    return parts[part.same]


# The model object Ruby gave an earlier part too, else one of its own, as DSPy's get_lm counts objects (module.py:213).
def _model(held: object, parts: dict[str, object], lm_from: str | None) -> None:
    leaf = _leaf(held)

    if lm_from is not None:
        leaf.lm = _leaf(parts[lm_from]).lm
    elif leaf.lm is not None and any(_leaf(each).lm is leaf.lm for each in parts.values()):
        # Another Ruby model of equal settings, which the table gave as the same: DSPy's copy shares its connection.
        leaf.lm = leaf.lm.copy()


def _leaf(module: object) -> dspy.Predict:
    return cast("dspy.Module", module).named_predictors()[0][1]


# Ruby keeps a variable apart from a method of its name; in Python, it would hide what the module holds.
def _hold(module: dspy.Module, name: str, held: object, path: str) -> None:
    # Listed, not read: reading forward makes DSPy warn (dspy/primitives/module.py:336-349).
    if name in dir(module):
        reason = f"a Ruby program's {path} would hide the {name} its DSPy module holds: rename the variable"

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
            tools = [standins.tool(each, ruby, teacher=description.teacher) for each in description.tools or []]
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
    request: int | None,
) -> list[dict[str, object]] | dict[str, dict[str, object]]:
    if isinstance(answers, list):
        # DSPy declares a list but reads answers with next (utils/dummies.py:80-82), so an iterator may stand in.
        return cast("list[dict[str, object]]", standins.Remaining(answers, ruby, request))

    return {text: dict(fields) for text, fields in answers.items()}


def _signature(fields: list[Field]) -> type[dspy.Signature]:
    inputs = ", ".join(_declared(each) for each in fields if each.role == "input")
    outputs = ", ".join(_declared(each) for each in fields if each.role == "output")
    signature = dspy.make_signature(f"{inputs} -> {outputs}", custom_types=conversion.declared_types(fields))

    for each in fields:
        # A description only when given: desc=None would show the model the word None.
        if each.desc is not None:
            signature = signature.with_updated_fields(each.name, desc=each.desc)

    return signature


def _declared(declared: Field) -> str:
    conversion.refuse_unwritten(declared)

    return declared.name if declared.type is None else f"{declared.name}: {declared.type}"
