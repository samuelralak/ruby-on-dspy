"""A program's state: DSPy's own save and load, and what a compile or a load gave, checked that Ruby holds it all."""

import contextlib
from typing import Final, Literal, cast, get_args

import dspy
from dspy.adapters.types.base_type import parts_from_text
from dspy.lm15 import AudioPart, DocumentPart, ImagePart

from dspy_rb.server import build, conversion, facts
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire.shapes import (
    JsonValue,
    LoadState,
    Predictor,
    PredictorState,
    ProgramState,
    RubyProgram,
    SaveState,
    StateLoaded,
    StateSaved,
)

type Source = Literal["compiled", "loaded"]

# DSPy's media by the part each one's format() makes (adapters/types/{image,audio,file}.py), which a save writes.
MEDIA: Final = {ImagePart: dspy.Image, AudioPart: dspy.Audio, DocumentPart: dspy.File}


class UnfitError(Exception):
    """State a compile or a load gave that a Ruby program cannot hold; a compile still ran."""


def saved(request: SaveState, ruby: Ruby) -> StateSaved:
    """Write the program's state to its JSON file, as DSPy's own save does."""
    build.program(request.program, ruby).save(request.path)

    return StateSaved(id=request.id)


def loaded(request: LoadState, ruby: Ruby) -> StateLoaded:
    """Load the program's state from its JSON file, as DSPy's own load does, and read it back as a compile's is."""
    program = build.program(request.program, ruby)

    program.load(request.path)

    return StateLoaded(id=request.id, state=read(program, request.program, ruby, "loaded"))


def read(result: dspy.Module, description: Predictor | RubyProgram, ruby: Ruby, source: Source) -> ProgramState:
    """Read each predictor DSPy's optimizers see in a compiled or loaded `result`, refusing state Ruby cannot hold."""
    rebuilt = build.program(description, ruby)
    leaves = dict(rebuilt.named_predictors())
    state = ProgramState(
        predictors=[_predictor(name, leaf, leaves.get(name), source) for name, leaf in result.named_predictors()],
        compiled=result._compiled,  # noqa: SLF001 - DSPy's own mark, which an optimizer sets on what it gives.
    )

    # What Ruby holds once it applies the state, built again as each of its calls builds it.
    for each in state.predictors:
        if each.name in leaves:
            build.apply(leaves[each.name], each.instructions, each.demos)

    _check(rebuilt, result, source)

    return state


# Its raw text only when it differs from what Ruby holds already; a loaded demo, a dict, its media read back.
def _predictor(name: str, leaf: dspy.Predict, held: dspy.Predict | None, source: Source) -> PredictorState:
    instructions = facts.instruction(leaf)
    unchanged = held is not None and facts.instruction(held) == instructions
    taking = {field: _holding(info.annotation) for field, info in leaf.signature.fields.items()}
    demos = [_read_back(each, taking) if isinstance(each, dict) and source == "loaded" else each for each in leaf.demos]

    return PredictorState(
        name=name,
        instructions=None if unchanged else instructions,
        demos=[conversion.wire_example(each) for each in demos],
    )


# The media an annotation names, inside it too; a History takes any.
def _holding(annotation: object) -> set[type]:
    history = isinstance(annotation, type) and issubclass(annotation, dspy.History)
    named = {each for each in MEDIA.values() if history or annotation is each}

    return named.union(*map(_holding, get_args(annotation)))


# Each field's media read back where its annotation names them; `_check` proves each renders so.
def _read_back(demo: dict[str, object], taking: dict[str, set[type]]) -> dict[str, object]:
    return {name: _media(item, taking.get(name, set())) for name, item in demo.items()}


def _media(item: object, taken: set[type]) -> object:
    match item:
        case dict():
            return {key: _media(each, taken) for key, each in cast("dict[object, object]", item).items()}
        case list():
            return [_media(each, taken) for each in cast("list[object]", item)]
        case str():
            return made if type(made := _medium(item)) in taken else item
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
