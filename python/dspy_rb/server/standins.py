"""Stand-ins: Python callables for Ruby's, so DSPy reads each with its own code, and each call asks Ruby."""

import inspect
import threading
import types
from collections.abc import Callable
from dataclasses import dataclass, field
from typing import Final, Self, cast

import dspy

from dspy_rb.server import conversion
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire.shapes import (
    GateCall,
    MetricCall,
    NextCall,
    PendingCall,
    ProgramCall,
    Returned,
    Tool,
    ToolArg,
    ToolCall,
    Values,
)

type Metric = Callable[[dspy.Example, dspy.Prediction], object]
type Gate = Callable[[PendingCall], None]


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


def gate(ruby: Ruby) -> Gate:
    """Give the gate that asks Ruby's gates of each call before it goes, raising what refuses it."""

    def standin(pending: PendingCall) -> None:
        def asked(callback: int, request: int) -> GateCall:
            return GateCall(id=callback, request=request, pending=pending)

        returned(ruby.ask(asked))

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
    """Give a module that calls Ruby's program back, its class named as the Ruby class."""
    return cast("type[_Program]", type(name, (_Program,), {}))(ruby)


# The default of a tool stand-in's optional argument: DSPy's call left it out, and Ruby fills the one it declares.
LEFT_OUT: Final = object()


@dataclass(eq=False)
class _Answers(threading.local):
    """A Ruby tool asked by its stand-in, and its last answer on each thread, which the stand-in keeps in no local."""

    name: str
    ruby: Ruby
    _answer: Returned | BaseException | None = field(init=False, default=None)

    def standin(self) -> object:
        """Ask Ruby's tool, its code given the tool's arguments after `self` as its only other locals (see `tool`)."""
        # Raised in this frame, named as the tool, so the traceback DSPy shows the model ends as a function's own.
        if self.failed(locals()):
            raise self.error()

        return self.value()

    def failed(self, args: dict[str, object]) -> bool:
        """Ask Ruby's tool with the arguments DSPy's call gave, any left out dropped; whether its answer is raised."""
        given = {key: item for key, item in args.items() if item is not self and item is not LEFT_OUT}

        def asked(callback: int, request: int) -> ToolCall:
            values = {key: conversion.value(item, key) for key, item in given.items()}

            return ToolCall(id=callback, request=request, tool=self.name, args=values)

        self._answer = self.ruby.ask(asked)

        return isinstance(self._answer, BaseException)

    def error(self) -> BaseException:
        """Give what Ruby's answer stands for, to raise."""
        return cast("BaseException", self._answer)

    def value(self) -> object:
        """Give what Ruby's tool returned."""
        return returned(cast("Returned", self._answer))

    # Shared, as a function is: GEPA deep-copies candidates (gepa_utils.py:209), and a thread-local cannot be pickled.
    def __deepcopy__(self, memo: dict[int, object]) -> Self:
        """Give itself, so a copy of its tool asks the same Ruby tool, its answers still each thread's own."""
        del memo

        return self


def tool(description: Tool, ruby: Ruby) -> dspy.Tool:
    """Give DSPy's Tool for a Ruby tool: a function DSPy reads and calls as a Python user's, each call asking Ruby."""
    name = description.name
    names = [each.name for each in description.args]
    positional = _positional(description.args)

    # A name no argument has, for the receiver its code reads by its place, ahead of the arguments.
    receiver = "self"

    while receiver in names:
        receiver = f"_{receiver}"

    # Python binds DSPy's call as a hand-written function's, raising its own TypeError for an absent argument.
    template = _Answers.standin
    code = template.__code__.replace(
        co_argcount=1 + positional,
        co_kwonlyargcount=len(names) - positional,
        co_nlocals=1 + len(names),
        co_varnames=(receiver, *names),
        co_name=name,
        co_qualname=name,
    )
    function = types.FunctionType(code, template.__globals__)
    hints = {each.name: _annotation(each.type) for each in description.args if each.type is not None}
    described = {each.name: each.desc for each in description.args if each.desc is not None}

    # Each read by dspy.Tool, as a hand-written function's are (adapters/types/tool.py:155-163).
    function.__doc__ = description.desc
    function.__annotations__ = hints
    function.__defaults__ = tuple(LEFT_OUT for each in description.args[:positional] if not each.required) or None
    function.__kwdefaults__ = {
        each.name: LEFT_OUT for each in description.args[positional:] if not each.required
    } or None
    setattr(function, "__signature__", _signature(receiver, description.args, positional, hints))  # noqa: B010 - functions declare no such attribute.

    return dspy.Tool(types.MethodType(function, _Answers(name, ruby)), arg_desc=described or None)


@dataclass(frozen=True)
class Remaining:
    """A DummyLM's list as DSPy reads it, one answer a call: each the one at the index Ruby gives, which Ruby keeps."""

    answers: list[Values]
    ruby: Ruby

    def __iter__(self) -> Self:
        """Give itself, as an iterator does."""
        return self

    # Asked on the calling thread, so an acall's next blocks its event loop (clients/engines/dummy_engine.py:51-52).
    def __next__(self) -> dict[str, object]:
        """Ask Ruby for the index of the next answer not yet used, and give that answer; none left ends the list."""

        def asked(callback: int, request: int) -> NextCall:
            return NextCall(id=callback, request=request)

        index = returned(self.ruby.ask(asked))

        if index is None:
            raise StopIteration

        # A Boolean is an int to Python, so answers[True] would be answers[1].
        if isinstance(index, bool) or not isinstance(index, int) or not 0 <= index < len(self.answers):
            message = f"Ruby gave {index!r}, which is no index of the {len(self.answers)} answers"

            raise IndexError(message)

        return dict(self.answers[index])


def returned(outcome: Returned | BaseException) -> object:
    """Give what Ruby's code returned, a Prediction for a prediction's outputs; raise what its answer stands for."""
    if isinstance(outcome, BaseException):
        raise outcome

    return outcome.value if outcome.prediction is None else dspy.Prediction(**outcome.prediction)


# Python takes no required positional parameter after a default one, so from there arguments are keyword-only.
def _positional(args: list[ToolArg]) -> int:
    defaulted = False

    for index, each in enumerate(args):
        if each.required and defaulted:
            return index

        defaulted = defaulted or not each.required

    return len(args)


# What DSPy reads of the stand-in, its receiver dropped as a bound method's, with the defaults Ruby declares.
def _signature(receiver: str, args: list[ToolArg], positional: int, hints: dict[str, object]) -> inspect.Signature:
    empty = inspect.Parameter.empty
    parameters = [
        inspect.Parameter(
            each.name,
            inspect.Parameter.POSITIONAL_OR_KEYWORD if index < positional else inspect.Parameter.KEYWORD_ONLY,
            default=empty if each.required else each.default,
            annotation=hints.get(each.name, empty),
        )
        for index, each in enumerate(args)
    ]

    return inspect.Signature([inspect.Parameter(receiver, inspect.Parameter.POSITIONAL_OR_KEYWORD), *parameters])


def _annotation(text: str) -> object:
    # Parsed by DSPy's own signature parser, as a signature's field types are.
    return dspy.make_signature(f"value: {text} -> output").fields["value"].annotation
