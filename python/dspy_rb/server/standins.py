"""Stand-ins: Python callables for Ruby's, so DSPy reads each with its own code, and each call asks Ruby."""

from collections.abc import Callable
from dataclasses import dataclass
from typing import cast

import dspy

from dspy_rb.server import conversion
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire.shapes import MetricCall, ProgramCall, Returned

type Metric = Callable[[dspy.Example, dspy.Prediction], object]


def metric(name: str, ruby: Ruby) -> Metric:
    """Give a metric function that asks Ruby's metric for each score, named as Python would name its counterpart."""

    def standin(example: dspy.Example, prediction: dspy.Prediction) -> object:
        def asked(callback: int, request: int) -> MetricCall:
            return MetricCall(
                id=callback,
                request=request,
                example=conversion.wire_example(example),
                prediction=conversion.outputs(prediction),
            )

        return returned(ruby.ask(asked))

    # DSPy names a table's column and a saved file's key after a function's own name (evaluate/evaluate.py:190, 199).
    standin.__name__ = name
    standin.__qualname__ = name

    return standin


@dataclass(eq=False)
class _Program(dspy.Module):
    """A Ruby program as DSPy calls one: each call asks Ruby with an example's inputs."""

    ruby: Ruby

    def forward(self, **inputs: object) -> object:
        """Ask Ruby's program for its prediction on `inputs`."""

        def asked(callback: int, request: int) -> ProgramCall:
            values = {name: conversion.value(item, name) for name, item in inputs.items()}

            return ProgramCall(id=callback, request=request, inputs=values)

        return returned(self.ruby.ask(asked))


def program(name: str, ruby: Ruby) -> dspy.Module:
    """Give a module that calls Ruby's program back, its class named as the Ruby class, which a host's callbacks see."""
    return cast("type[_Program]", type(name, (_Program,), {}))(ruby)


def returned(outcome: Returned | BaseException) -> object:
    """Give what Ruby's code returned, a Prediction for a prediction's outputs; raise what its answer stands for."""
    if isinstance(outcome, BaseException):
        raise outcome

    return outcome.value if outcome.prediction is None else dspy.Prediction(**outcome.prediction)
