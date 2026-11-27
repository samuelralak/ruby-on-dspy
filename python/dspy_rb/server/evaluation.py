"""DSPy's Evaluate, run as DSPy runs it, over a predictor or a Ruby program and a metric."""

from collections.abc import Callable
from typing import cast

import dspy

from dspy_rb.server import build, conversion, standins
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire import lines
from dspy_rb.wire.shapes import Evaluate, Evaluated, Predictor, Row, RubyProgram


def program(description: Predictor | RubyProgram, ruby: Ruby) -> dspy.Module:
    """Give DSPy's own predictor for a description, or the stand-in that calls a Ruby program back."""
    match description:
        case RubyProgram(ruby=name):
            return standins.program(ruby, name)
        case Predictor():
            return build.predictor(description).module


def evaluate(request: Evaluate, scored: dspy.Module, metric: Callable[..., object]) -> Evaluated:
    """Run DSPy's own Evaluate, made with the options given and called with the overrides, which DSPy itself applies."""
    devset = [conversion.example(each) for each in request.devset]
    options = cast("dict[str, object]", lines.dump(request.options))
    overrides = cast("dict[str, object]", lines.dump(request.overrides))
    result = dspy.Evaluate(devset=devset, metric=metric, **options)(scored, **overrides)
    results = cast("list[tuple[dspy.Example, dspy.Prediction, object]]", result.results)
    rows = [
        Row(prediction=conversion.outputs(prediction), score=conversion.score(score))
        for _, prediction, score in results
    ]

    return Evaluated(id=request.id, score=cast("float", result.score), rows=rows)


def threads(request: Evaluate) -> int:
    """Give how many workers DSPy's Evaluate runs: its call's num_threads, else its own, else DSPy's setting.

    As DSPy reads them (evaluate/evaluate.py:151, utils/parallelizer.py:50).
    """
    return request.overrides.num_threads or request.options.num_threads or dspy.settings.num_threads
