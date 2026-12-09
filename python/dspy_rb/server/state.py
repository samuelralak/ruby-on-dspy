"""A program's state: DSPy's own save and load, and what a compile or a load gave, checked that Ruby holds it all."""

import contextlib
import re
from collections.abc import Mapping
from typing import Final, Literal, cast

import dspy
from dspy.adapters.types.base_type import parts_from_text
from dspy.clients.base_lm import LM_CLASS_STATE_KEY
from dspy.lm15 import AudioPart, DocumentPart, ImagePart
from dspy.predict.predict import UNSAFE_LM_STATE_KEYS
from dspy.utils import dummies

from dspy_rb.server import build, conversion, facts, standins
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire.lines import RefusedError
from dspy_rb.wire.shapes import (
    KEY_NAME,
    LM,
    QUERIED,
    QUERY_NAME,
    USERINFO,
    DummyLM,
    JsonValue,
    LoadState,
    Predictor,
    PredictorState,
    ProgramState,
    RubyProgram,
    SaveState,
    StateLoaded,
    StateSaved,
    Values,
)

type Source = Literal["compiled", "loaded"]

# DSPy's media by the part each one's format() makes (adapters/types/{image,audio,file}.py), which a save writes.
MEDIA: Final = {ImagePart: dspy.Image, AudioPart: dspy.Audio, DocumentPart: dspy.File}

# A name that may hold a key and a URL's password, by Ruby's rules (lib/dspy_rb/secrets.rb), which its inspect hides.
KEYED: Final = re.compile(KEY_NAME)
QUERY_KEYED: Final = re.compile(QUERY_NAME)
PASSWORD: Final = re.compile(USERINFO)


class UnfitError(Exception):
    """State a compile or a load gave that a Ruby program cannot hold; a compile still ran."""


def saved(request: SaveState, ruby: Ruby) -> StateSaved:
    """Write the program's state to its JSON file, else give it, as DSPy's save and dump_state do, refusing a key."""
    program = build.program(request.program, ruby, lms=None)

    # DSPy's dump writes every option but api_key (clients/base_lm.py:242).
    for name, leaf in program.named_predictors():
        held = None if leaf.lm is None else _keyed(leaf.lm.kwargs)

        if held is not None:
            reason = (
                f"{_step(name)}'s LM holds {held}, which save would write to the file: "
                "save with_lm(nil), and a load keeps your code's LM"
            )

            raise RefusedError(reason)

    if request.path is None:
        return StateSaved(id=request.id, state=conversion.value(program.dump_state(), "the state"))

    program.save(request.path)

    return StateSaved(id=request.id)


def loaded(request: LoadState, ruby: Ruby) -> StateLoaded:
    """Load the program's state from its JSON file or a dump, as DSPy's load and load_state do, and read it back."""
    program = build.program(request.program, ruby, lms=None)

    if isinstance(request.source, str):
        program.load(request.source)
    else:
        program.load_state(request.source)

    return StateLoaded(id=request.id, state=read(program, request.program, ruby, "loaded"))


def read(result: dspy.Module, description: Predictor | RubyProgram, ruby: Ruby, source: Source) -> ProgramState:
    """Read each predictor DSPy's optimizers see in a compiled or loaded `result`, refusing state Ruby cannot hold."""
    rebuilt = build.program(description, ruby, lms=None)
    leaves = dict(rebuilt.named_predictors())
    state = ProgramState(
        predictors=[_predictor(name, leaf, leaves.get(name), source) for name, leaf in result.named_predictors()],
        compiled=result._compiled,  # noqa: SLF001 - DSPy's own mark, which an optimizer sets on what it gives.
    )

    # What Ruby holds once it applies the state, built again as each of its calls builds it.
    for each in state.predictors:
        if each.name in leaves:
            build.apply(leaves[each.name], each.instructions, each.demos, each.decisions)

    # Each LM set aside once read back, as DSPy can't dump a DummyLM (dspy/utils/dummies.py:16).
    for _, leaf in [*rebuilt.named_predictors(), *result.named_predictors()]:
        leaf.lm = None

    _check(rebuilt, result, source)

    return state


# Its raw text and decisions only where they differ from what Ruby holds; a loaded demo, a dict, its media read back.
def _predictor(name: str, leaf: dspy.Predict, held: dspy.Predict | None, source: Source) -> PredictorState:
    instructions = facts.instruction(leaf)
    unchanged = held is not None and facts.instruction(held) == instructions
    demos = [_read_back(each, leaf) if isinstance(each, dict) and source == "loaded" else each for each in leaf.demos]

    return PredictorState(
        name=name,
        instructions=None if unchanged else instructions,
        demos=[conversion.wire_example(each) for each in demos],
        decisions=_decisions(leaf.fields, {} if held is None else held.fields),
        lm=_lm(name, leaf.lm, None if held is None else held.lm),
    )


# The LM it holds, as Ruby described the one it gave where DSPy's state of it is unchanged; else from that state.
def _lm(name: str, holds: dspy.BaseLM | None, gave: dspy.BaseLM | None) -> LM | DummyLM | None:
    if holds is None:
        return None

    # Ruby's keys come from its environment alone, so a loaded LM holding one, as save refuses, is refused.
    held = _keyed(holds.kwargs)

    if held is not None and not hasattr(holds, standins.BUILT):
        reason = (
            f"the LM loaded for {_step(name)} holds {held}, which is refused: "
            'set its "lm" to null in the file to keep your code\'s LM'
        )

        raise RefusedError(reason)

    if gave is not None and _lm_state(holds) == _lm_state(gave):
        return cast("tuple[LM | DummyLM, object]", getattr(gave, standins.BUILT))[0]

    state = cast("dict[str, JsonValue]", conversion.value(holds.dump_state(), "lm"))
    model = cast("str", state.pop("model"))

    return LM(model=model, options={name: each for name, each in state.items() if name != LM_CLASS_STATE_KEY})


# The first option holding a key: named as one, in a header or query so named, or as a URL's password; never deeper.
def _keyed(options: Mapping[str, object]) -> str | None:
    return next((name for name, each in options.items() if _holds_key(name, each)), None)


def _holds_key(name: str, value: object) -> bool:
    if KEYED.search(name):
        return True

    # LiteLLM sends either map as the request's headers, headers first (litellm/main.py:5793).
    match value:
        case dict() if name in ("headers", "extra_headers"):
            return any(KEYED.search(header) for header in cast("dict[str, object]", value))
        case dict() if name == QUERIED:
            return any(QUERY_KEYED.search(parameter) for parameter in cast("dict[str, object]", value))
        case str():
            return PASSWORD.search(value) is not None
        case _:
            return False


# A predictor by DSPy's name for it, which is self for a lone Predict.
def _step(name: str) -> str:
    return "the predictor" if name == "self" else name


# An LM's dump less the hosts a load drops, so its own loads back whole; a DummyLM's description (utils/dummies.py:16).
def _lm_state(lm: dspy.BaseLM | None) -> object:
    if isinstance(lm, dummies.DummyLM):
        return getattr(lm, standins.BUILT)[0]

    return None if lm is None else {k: v for k, v in lm.dump_state().items() if k not in UNSAFE_LM_STATE_KEYS}


# Each output's decisions that changed, and one dropped as null, as Ruby's with_fields takes them; None when none did.
def _decisions(gave: dict[str, object], holds: dict[str, object]) -> Values | None:
    changed = {name: conversion.value(each, f"fields.{name}") for name, each in gave.items() if holds.get(name) != each}
    dropped: Values = {name: None for name in holds if name not in gave}

    return {**changed, **dropped} or None


# Each medium read back in any field, and each record as its field's model, as a save wrote it; `_check` proves it.
def _read_back(demo: dict[str, object], leaf: dspy.Predict) -> dict[str, object]:
    return {name: conversion.modeled(_media(item), leaf.signature.fields.get(name)) for name, item in demo.items()}


def _media(item: object) -> object:
    match item:
        case dict():
            return {key: _media(each) for key, each in cast("dict[object, object]", item).items()}
        case list():
            return [_media(each) for each in cast("list[object]", item)]
        case str():
            return _medium(item)
        case _:
            return item


# Text that is one part a medium makes, as that medium again; any other text, a part by its path too, as it was.
def _medium(text: str) -> object:
    with contextlib.suppress(ValueError, KeyError, TypeError):
        match parts_from_text(text):
            case (ImagePart(url=str() as url),):
                return dspy.Image(url)
            case (DocumentPart(file_id=str() as file_id),):
                return dspy.File(file_id=file_id)
            case (ImagePart(data=str()) | AudioPart(data=str()) | DocumentPart(data=str()) as part,):
                return MEDIA[type(part)](f"data:{part.media_type};base64,{part.data}")
            case _:
                pass

    return text


# Each state as it crosses, so a value the wire reshapes, as a set or a tuple, is no difference.
def _check(rebuilt: dspy.Module, result: dspy.Module, source: Source) -> None:
    holds = cast("dict[str, JsonValue]", conversion.value(rebuilt.dump_state(), "state"))
    gave = cast("dict[str, JsonValue]", conversion.value(result.dump_state(), "state"))

    for name in [*gave, *(each for each in holds if each not in gave)]:
        where = _difference(holds.get(name), gave.get(name), "")

        if where is not None:
            what = f"{name}'s {where}" if where else name
            reason = f"a Ruby program cannot hold the {source} {what}"

            raise UnfitError(reason)


# Where two states first differ, by key and index; None where they do not.
def _difference(holds: JsonValue, gave: JsonValue, path: str) -> str | None:
    if holds == gave:
        return None

    inner: list[tuple[JsonValue, JsonValue, str]] = []

    if isinstance(holds, dict) and isinstance(gave, dict):
        keys = [*gave, *(key for key in holds if key not in gave)]
        inner = [(holds.get(key), gave.get(key), f"{path}.{key}" if path else key) for key in keys]
    elif isinstance(holds, list) and isinstance(gave, list) and len(holds) == len(gave):
        pairs = enumerate(zip(holds, gave, strict=True))
        inner = [(held, given, f"{path}[{index}]") for index, (held, given) in pairs]

    return next((found for each in inner if (found := _difference(*each)) is not None), path)
