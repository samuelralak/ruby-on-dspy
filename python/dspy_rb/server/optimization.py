"""DSPy's optimizers, run as DSPy runs them on a predictor or a Ruby program's stand-in, what they give read back."""

import dataclasses
from typing import Final, cast

import dspy
from dspy.experimental import ReAnchor
from dspy.teleprompt import Teleprompter

from dspy_rb.server import build, conversion, evaluation, state
from dspy_rb.server.conversion import Fields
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
    "re_anchor": ReAnchor,
}


def compiled(request: Compile, ruby: Ruby, *, lms: build.LMTable) -> Compiled:
    """Compile the student with the optimizer made with its options and called with its compile's, as DSPy's docs do."""
    student = build.program(request.student, ruby, lms=lms)
    fields = conversion.declaring(student, request.student)
    compiling = {} if request.compiling is None else options(request.compiling, ruby, request.id, fields, lms=lms)
    trainset = [conversion.example(each, fields) for each in request.trainset]

    optimizer = OPTIMIZERS[request.optimizer.name](**options(request.optimizer, ruby, request.id, fields, lms=lms))
    result = optimizer.compile(student, trainset=trainset, **compiling)
    detailed = _detailed(result)

    return Compiled(
        id=request.id,
        state=state.read(result, request.student, ruby, "compiled"),
        results=cast("shapes.Values | None", conversion.value(detailed, "detailed_results")),
        typed=conversion.typed(detailed),
        report=_report(optimizer),
    )


def options(view: object, ruby: Ruby, request: int, fields: Fields, *, lms: build.LMTable) -> dict[str, object]:
    """Give an optimizer's options or its compile's by DSPy's names, each as its kind; None for each `none` lists."""
    given = cast("dict[str, object]", _taken(view, ruby, request, fields, lms=lms))
    none = cast("list[str]", given.pop("none", []))

    # The optimizer's name tags its options and its compile's alike; DSPy takes neither.
    del given["name"]

    return given | dict.fromkeys(none)


# Each kind as DSPy takes it; a model built anew, since an optimizer may write into it (simba_utils.py:22-24).
def _taken(item: object, ruby: Ruby, request: int, fields: Fields, *, lms: build.LMTable) -> object:
    match item:
        case LM():
            return build.lm(item)
        case DummyLM():
            return build.dummy_lm(item, ruby, request)
        case Metric() | RubyMetric():
            return evaluation.metric(item, ruby)
        case Predictor() | RubyProgram():
            return build.program(item, ruby, lms=lms)
        case Example():
            return conversion.example(item, fields)
        case _:
            return _held(item, ruby, request, fields, lms=lms)


# What a struct or a list holds, each as its kind; anything else as the wire gives it.
def _held(item: object, ruby: Ruby, request: int, fields: Fields, *, lms: build.LMTable) -> object:
    if isinstance(item, list):
        return [_taken(each, ruby, request, fields, lms=lms) for each in cast("list[object]", item)]

    if dataclasses.is_dataclass(item) and not isinstance(item, type):
        present = ((each.name, getattr(item, each.name)) for each in dataclasses.fields(item))

        return {name: _taken(value, ruby, request, fields, lms=lms) for name, value in present if value is not None}

    return lines.dump(item)


# GEPA's detailed results where track_stats asks (dspy/teleprompt/gepa/gepa.py:686-689), as its to_dict.
def _detailed(result: dspy.Module) -> dict[str, object] | None:
    detailed = getattr(result, "detailed_results", None)

    return None if detailed is None else cast("dict[str, object]", detailed.to_dict())


# ReAnchor's report, which DSPy keeps on the optimizer, not the program (dspy/teleprompt/reanchor/reanchor.py:74-78).
def _report(optimizer: Teleprompter) -> shapes.Values | None:
    report = optimizer.report if isinstance(optimizer, ReAnchor) else None

    return cast("shapes.Values | None", conversion.value(report, "report"))
