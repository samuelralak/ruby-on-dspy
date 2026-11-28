"""Stand-ins: Python callables for Ruby's, so DSPy reads each with its own code, and each call asks Ruby."""

import inspect
from collections.abc import Callable
from dataclasses import dataclass
from typing import cast

import dspy

from dspy_rb.server import conversion
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire.shapes import MetricCall, ProgramCall, Returned, Tool, ToolCall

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


def tool(description: Tool, ruby: Ruby) -> dspy.Tool:
    """Give DSPy's Tool for a Ruby tool: a function DSPy reads as it reads a Python user's, each call asking Ruby."""
    name = description.name

    def standin(**args: object) -> object:
        def asked(callback: int, request: int) -> ToolCall:
            values = {key: conversion.value(item, key) for key, item in args.items()}

            return ToolCall(id=callback, request=request, tool=name, args=values)

        outcome = ruby.ask(asked)

        # Raised in this frame, renamed as the tool, so the traceback DSPy shows the model ends as a function's own.
        if isinstance(outcome, BaseException):
            raise outcome

        return returned(outcome)

    keyword = inspect.Parameter.KEYWORD_ONLY
    empty = inspect.Parameter.empty
    hints = {each.name: _annotation(each.type) for each in description.args if each.type is not None}
    parameters = [
        inspect.Parameter(
            each.name,
            keyword,
            default=empty if each.required else each.default,
            annotation=hints.get(each.name, empty),
        )
        for each in description.args
    ]
    described = {each.name: each.desc for each in description.args if each.desc is not None}

    # Each read by dspy.Tool, as a hand-written function's are (adapters/types/tool.py:155-163); the code's name is the
    # one the traceback of a raising call shows the model.
    standin.__name__ = name
    standin.__qualname__ = name
    standin.__doc__ = description.desc
    standin.__code__ = standin.__code__.replace(co_name=name, co_qualname=name)
    standin.__annotations__ = hints
    setattr(standin, "__signature__", inspect.Signature(parameters))  # noqa: B010 - functions declare no such attribute.

    return dspy.Tool(standin, arg_desc=described or None)


def returned(outcome: Returned | BaseException) -> object:
    """Give what Ruby's code returned, a Prediction for a prediction's outputs; raise what its answer stands for."""
    if isinstance(outcome, BaseException):
        raise outcome

    return outcome.value if outcome.prediction is None else dspy.Prediction(**outcome.prediction)


def _annotation(text: str) -> object:
    # Parsed by DSPy's own signature parser, as a signature's field types are.
    return dspy.make_signature(f"value: {text} -> output").fields["value"].annotation
