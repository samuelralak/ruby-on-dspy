"""DSPy's Evaluate and its metrics, run as DSPy runs them, over a predictor or a Ruby program."""

from collections.abc import Callable
from functools import partial
from typing import Final, cast

import dspy
from dspy.datasets import MATH
from dspy.datasets.gsm8k import gsm8k_metric
from dspy.evaluate import CompleteAndGrounded, SemanticF1, answer_exact_match, answer_passage_match

from dspy_rb.server import build, conversion, data, standins
from dspy_rb.server.ruby import Ruby
from dspy_rb.server.traffic import Judges
from dspy_rb.wire import lines
from dspy_rb.wire.shapes import (
    Evaluate,
    Evaluated,
    Measure,
    Measured,
    Metric,
    Predictor,
    Result,
    RubyMetric,
    RubyProgram,
)

# DSPy's metric functions, by the names Ruby's factories give them. MATH's is a method of a loaded MATH, as a Python
# user takes it, which reads nothing of its dataset (datasets/math.py:27-33), so it is one of a MATH never loaded.
FUNCTIONS: Final[dict[str, Callable[..., object]]] = {
    "answer_exact_match": answer_exact_match,
    "answer_passage_match": answer_passage_match,
    "gsm8k_metric": gsm8k_metric,
    "math_metric": MATH.__new__(MATH).metric,
}

# DSPy's metric modules, whose judges are predictors of their own.
MODULES: Final[dict[str, type[dspy.Module]]] = {
    "semantic_f1": SemanticF1,
    "complete_and_grounded": CompleteAndGrounded,
}


def program(description: Predictor | RubyProgram, ruby: Ruby) -> dspy.Module:
    """Give DSPy's own predictor for a description, or the stand-in that calls a Ruby program back."""
    match description:
        case RubyProgram(ruby=name):
            return standins.program(name, ruby)
        case Predictor():
            return build.predictor(description, ruby).module


def metric(description: Metric | RubyMetric, ruby: Ruby) -> Callable[..., object]:
    """Give one of DSPy's own metrics, or the stand-in that asks Ruby's."""
    match description:
        case RubyMetric(ruby=name):
            return standins.metric(name, ruby)
        case Metric():
            return builtin(description)


def builtin(description: Metric) -> Callable[..., object]:
    """Give DSPy's own metric, its options passed as a Python user passes them, for DSPy to check."""
    if description.name == "math_metric":
        data.need("math_equivalence")

    options = cast("dict[str, object]", lines.dump(description))

    del options["name"]

    if description.name in MODULES:
        return MODULES[description.name](**options)

    # A function with options is a partial, so DSPy names its column `partial`, as it does a Python user's.
    function = FUNCTIONS[description.name]

    return partial(function, **options) if options else function


def judges(measured: Callable[..., object]) -> Judges:
    """Name each judge of one of DSPy's metric modules by the module's class and DSPy's path to it."""
    if not isinstance(measured, dspy.Module):
        return ()

    return tuple((leaf, f"{type(measured).__name__}.{name}") for name, leaf in measured.named_predictors())


def evaluate(request: Evaluate, scored: dspy.Module, metric: Callable[..., object]) -> Evaluated:
    """Run DSPy's own Evaluate, made with the options given and called with the overrides, which DSPy itself applies."""
    devset = [conversion.example(each) for each in request.devset]
    options = cast("dict[str, object]", lines.dump(request.options))
    overrides = cast("dict[str, object]", lines.dump(request.overrides))
    result = dspy.Evaluate(devset=devset, metric=metric, **options)(scored, **overrides)
    scored_results = cast("list[tuple[dspy.Example, dspy.Prediction, object]]", result.results)
    results = [
        Result(prediction=conversion.outputs(prediction), score=conversion.score(score))
        for _, prediction, score in scored_results
    ]

    return Evaluated(id=request.id, score=cast("float", result.score), results=results)


def measure(request: Measure, measured: Callable[..., object]) -> Measured:
    """Call one of DSPy's metrics once, on the example and the outputs given."""
    score = measured(conversion.example(request.example), dspy.Prediction(**request.prediction))

    return Measured(id=request.id, score=conversion.score(score))


def threads(request: Evaluate) -> int:
    """Give how many workers DSPy's Evaluate runs: its call's num_threads, else its own, else DSPy's setting."""
    called = request.overrides.num_threads

    # The call's unless None (evaluate/evaluate.py:151), then DSPy's setting for any falsy one (parallelizer.py:50).
    return (called if called is not None else request.options.num_threads) or dspy.settings.num_threads
