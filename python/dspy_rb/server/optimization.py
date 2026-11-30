"""DSPy's optimizers, run as DSPy runs them on a predictor or a Ruby program's stand-in, what they give read back."""

from typing import Final, cast

import dspy
from dspy.teleprompt import Teleprompter

from dspy_rb.server import build, conversion, state
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire import lines
from dspy_rb.wire.shapes import Compile, Compiled

# DSPy's optimizers by Ruby's names.
OPTIMIZERS: Final[dict[str, type[Teleprompter]]] = {
    "labeled_few_shot": dspy.LabeledFewShot,
}


def compiled(request: Compile, ruby: Ruby) -> Compiled:
    """Compile the student with the optimizer made with its options and called with its compile's, as DSPy's docs do."""
    student = build.program(request.student, ruby)
    compiling = {} if request.compiling is None else _options(request.compiling)
    trainset = [conversion.example(each) for each in request.trainset]

    optimizer = OPTIMIZERS[request.optimizer.name](**_options(request.optimizer))
    result = optimizer.compile(student, trainset=trainset, **compiling)

    return Compiled(id=request.id, state=state.read(result, request.student, ruby))


def _options(view: object) -> dict[str, object]:
    options = cast("dict[str, object]", lines.dump(view))

    # The optimizer's name tags its options and its compile's alike; DSPy takes neither.
    del options["name"]

    return options
