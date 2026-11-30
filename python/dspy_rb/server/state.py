"""A program's state: DSPy's own save and load, and what a compile or a load gave, checked that Ruby holds it all."""

from typing import Literal, cast

import dspy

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
        predictors=[_predictor(name, leaf, leaves.get(name)) for name, leaf in result.named_predictors()],
        compiled=result._compiled,  # noqa: SLF001 - DSPy's own mark, which an optimizer sets on what it gives.
    )

    # What Ruby holds once it applies the state, built again as each of its calls builds it.
    for each in state.predictors:
        if each.name in leaves:
            build.apply(leaves[each.name], each.instructions, each.demos)

    _check(rebuilt, result, source)

    return state


# Its raw text only when it differs from what Ruby holds already.
def _predictor(name: str, leaf: dspy.Predict, held: dspy.Predict | None) -> PredictorState:
    instructions = facts.instruction(leaf)
    unchanged = held is not None and facts.instruction(held) == instructions

    return PredictorState(
        name=name,
        instructions=None if unchanged else instructions,
        demos=[conversion.wire_example(each) for each in leaf.demos],
    )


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
