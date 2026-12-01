"""DSPy's optimizers, run as DSPy runs them on a predictor or a Ruby program's stand-in, what they give read back."""

import dataclasses
from typing import Final, cast

import dspy
from dspy.teleprompt import Teleprompter

from dspy_rb.server import build, conversion, evaluation, state
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire import lines
from dspy_rb.wire.shapes import LM, Compile, Compiled, DummyLM, Metric, Predictor, RubyMetric, RubyProgram

# DSPy's optimizers by Ruby's names.
OPTIMIZERS: Final[dict[str, type[Teleprompter]]] = {
    "labeled_few_shot": dspy.LabeledFewShot,
    "bootstrap_few_shot": dspy.BootstrapFewShot,
}


def compiled(request: Compile, ruby: Ruby) -> Compiled:
    """Compile the student with the optimizer made with its options and called with its compile's, as DSPy's docs do."""
    student = build.program(request.student, ruby)
    compiling = {} if request.compiling is None else options(request.compiling, ruby, request.id)
    trainset = [conversion.example(each) for each in request.trainset]

    optimizer = OPTIMIZERS[request.optimizer.name](**options(request.optimizer, ruby, request.id))
    result = optimizer.compile(student, trainset=trainset, **compiling)

    return Compiled(id=request.id, state=state.read(result, request.student, ruby, "compiled"))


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
        case _ if dataclasses.is_dataclass(item) and not isinstance(item, type):
            present = ((each.name, getattr(item, each.name)) for each in dataclasses.fields(item))

            return {name: _taken(value, ruby, request) for name, value in present if value is not None}
        case _:
            return lines.dump(item)
