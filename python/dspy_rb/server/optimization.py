"""DSPy's optimizers, run as DSPy runs them on a predictor or a Ruby program's stand-in, what they give read back."""

import dataclasses
from typing import Any, Final, cast

import dspy
from dspy.teleprompt import Teleprompter

from dspy_rb.server import build, conversion, evaluation, state
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire import lines, shapes
from dspy_rb.wire.shapes import LM, Compile, Compiled, DummyLM, Example, Metric, Predictor, RubyMetric, RubyProgram

# DSPy's optimizers by Ruby's names.
OPTIMIZERS: Final[dict[str, type[Teleprompter]]] = {
    "labeled_few_shot": dspy.LabeledFewShot,
    "bootstrap_few_shot": dspy.BootstrapFewShot,
    "gepa": dspy.GEPA,
    "mipro_v2": dspy.MIPROv2,
    "bootstrap_few_shot_with_optuna": dspy.BootstrapFewShotWithOptuna,
    "bootstrap_few_shot_with_random_search": dspy.BootstrapFewShotWithRandomSearch,
    "simba": dspy.SIMBA,
}


def compiled(request: Compile, ruby: Ruby) -> Compiled:
    """Compile the student with the optimizer made with its options and called with its compile's, as DSPy's docs do."""
    student = build.program(request.student, ruby)
    compiling = {} if request.compiling is None else options(request.compiling, ruby, request.id)
    trainset = [conversion.example(each) for each in request.trainset]

    optimizer = OPTIMIZERS[request.optimizer.name](**options(request.optimizer, ruby, request.id))
    result = optimizer.compile(student, trainset=trainset, **compiling)

    return Compiled(
        id=request.id,
        state=state.read(result, request.student, ruby, "compiled"),
        results=_results(result),
    )


def options(view: object, ruby: Ruby, request: int) -> dict[str, object]:
    """Give an optimizer's options or its compile's by DSPy's names, each as its kind; None for each `none` lists."""
    given = cast("dict[str, object]", _taken(view, ruby, request))
    none = cast("list[str]", given.pop("none", []))

    # The optimizer's name tags its options and its compile's alike; DSPy takes neither.
    del given["name"]

    return given | dict.fromkeys(none)


# Each kind as DSPy takes it; a model built anew, since an optimizer may write into it (simba_utils.py:22-24).
def _taken(item: object, ruby: Ruby, request: int) -> object:
    match item:
        case LM():
            return build.lm(item)
        case DummyLM():
            return build.dummy_lm(item, ruby, request)
        case Metric() | RubyMetric():
            return evaluation.metric(item, ruby)
        case Predictor() | RubyProgram():
            return build.program(item, ruby)
        case Example():
            return conversion.example(item)
        case _:
            return _held(item, ruby, request)


# What a struct or a list holds, each as its kind; anything else as the wire gives it.
def _held(item: object, ruby: Ruby, request: int) -> object:
    if isinstance(item, list):
        return [_taken(each, ruby, request) for each in cast("list[object]", item)]

    if dataclasses.is_dataclass(item) and not isinstance(item, type):
        present = ((each.name, getattr(item, each.name)) for each in dataclasses.fields(item))

        return {name: _taken(value, ruby, request) for name, value in present if value is not None}

    return lines.dump(item)


# GEPA's detailed results where track_stats asks (dspy/teleprompt/gepa/gepa.py:686-689): to_dict, each output's fields.
def _results(result: dspy.Module) -> shapes.Values | None:
    detailed = getattr(result, "detailed_results", None)

    if detailed is None:
        return None

    given = cast("dict[str, Any]", detailed.to_dict())
    best = cast("dict[int, list[tuple[int, dspy.Prediction]]] | None", given["best_outputs_valset"])

    if best is not None:
        given["best_outputs_valset"] = {
            row: [(index, conversion.outputs(made)) for index, made in each] for row, each in best.items()
        }

    return cast("shapes.Values", conversion.value(given, "detailed_results"))
