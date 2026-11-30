"""DSPy's optimizers, run as DSPy runs them on a predictor or a Ruby program's stand-in, what they give read back."""

from typing import Final, cast

import dspy

from dspy_rb.server import build, conversion, state
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire import lines
from dspy_rb.wire.shapes import Compile, Compiled

# DSPy's optimizers by Ruby's names.
OPTIMIZERS: Final[dict[str, type[dspy.LabeledFewShot]]] = {
    "labeled_few_shot": dspy.LabeledFewShot,
}


def compiled(request: Compile, ruby: Ruby) -> Compiled:
    """Compile the student with the optimizer made with its options and called with its compile's, as DSPy's docs do."""
    student = build.program(request.student, ruby)
    options = cast("dict[str, object]", lines.dump(request.optimizer))
    compiling = {} if request.compiling is None else cast("dict[str, object]", lines.dump(request.compiling))
    trainset = [conversion.example(each) for each in request.trainset]

    del options["name"]

    optimizer = OPTIMIZERS[request.optimizer.name](**options)
    result = optimizer.compile(student, trainset=trainset, **compiling)

    return Compiled(id=request.id, state=state.read(result, request.student, ruby))
