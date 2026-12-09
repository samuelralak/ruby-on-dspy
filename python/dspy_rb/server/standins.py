"""Stand-ins: Python callables for Ruby's, so DSPy reads each with its own code, and each call asks Ruby."""

import inspect
import keyword
import threading
import types
from collections.abc import Callable
from dataclasses import dataclass, field
from typing import ClassVar, Final, Self, cast

import dspy
from dspy.propose import utils

from dspy_rb.server import conversion, facts
from dspy_rb.server.ruby import Ruby, RubyError
from dspy_rb.wire.shapes import (
    LM,
    DummyLM,
    GateCall,
    InForce,
    MetricCall,
    NextCall,
    Parameter,
    PendingCall,
    ProgramCall,
    Returned,
    RubyMetric,
    Tool,
    ToolArg,
    ToolCall,
    Values,
)

type Metric = Callable[..., object]
type Gate = Callable[[PendingCall, dspy.BaseLM], None]

# The attribute each LM built for Ruby holds: the description it was built from, and its options then.
BUILT: Final = "dspy_rb_built"

# Ruby's kinds of parameter as Python's; an optional one defaults to None, which Ruby reads as nil.
KINDS: Final = {
    "req": inspect.Parameter.POSITIONAL_OR_KEYWORD,
    "opt": inspect.Parameter.POSITIONAL_OR_KEYWORD,
    "rest": inspect.Parameter.VAR_POSITIONAL,
    "keyreq": inspect.Parameter.KEYWORD_ONLY,
    "key": inspect.Parameter.KEYWORD_ONLY,
    "keyrest": inspect.Parameter.VAR_KEYWORD,
}


def metric(description: RubyMetric, ruby: Ruby) -> Metric:
    """Give a function taking the Ruby metric's parameters, which asks it for each score with what DSPy passed."""
    signature = inspect.Signature([_parameter(each, index) for index, each in enumerate(description.parameters)])

    def standin(*given: object) -> object:
        # Bound as a hand-written function's call is, so a count the metric cannot take raises Python's TypeError.
        signature.bind(*given)

        example, prediction, trace, pred_name, pred_trace = (*given, None, None, None, None, None)[:5]

        def asked(callback: int, request: int) -> MetricCall:
            return MetricCall(
                id=callback,
                request=request,
                given=len(given),
                example=conversion.wire_example(cast("dspy.Example", example)),
                prediction=None if prediction is None else conversion.outputs(cast("dspy.Prediction", prediction)),
                typed=conversion.typed(cast("dspy.Prediction | None", prediction)),
                trace=None if trace is None else conversion.trace(cast("conversion.Trace", trace)),
                pred_name=cast("str | None", pred_name),
                pred_trace=None if pred_trace is None else conversion.trace(cast("conversion.Trace", pred_trace)),
                in_force=in_force(),
            )

        return returned(ruby.ask(asked))

    # DSPy names a table's column and a saved file's key after a function's own name (evaluate/evaluate.py:190, 199).
    standin.__name__ = description.ruby
    standin.__qualname__ = description.ruby
    setattr(standin, "__signature__", signature)  # noqa: B010 - functions declare no such attribute.

    return standin


def in_force(lm: dspy.BaseLM | None = None) -> InForce | None:
    """Describe `lm`, else dspy.settings.lm, as Ruby described it, with DSPy's changes since; None where unknown."""
    model = dspy.settings.lm if lm is None else lm
    built = cast("tuple[LM | DummyLM, dict[str, object]] | None", getattr(model, BUILT, None))

    if built is None:
        return None

    described, options = built
    now = cast("dspy.BaseLM", model).kwargs
    changes = {name: value for name, value in now.items() if name not in options or options[name] != value}

    # An option removed is no change a copy can make, and a key never crosses.
    if "api_key" in changes or any(name not in now for name in options):
        return None

    return InForce(lm=described, changes={name: conversion.value(value, name) for name, value in changes.items()})


def gate(ruby: Ruby) -> Gate:
    """Give the gate that asks Ruby's gates of each call before it goes, raising what refuses it."""

    # Its code reads the LM the call goes to, which may be a predictor's own (dspy/predict/predict.py:160).
    def standin(pending: PendingCall, lm: dspy.BaseLM) -> None:
        def asked(callback: int, request: int) -> GateCall:
            return GateCall(id=callback, request=request, pending=pending, in_force=in_force(lm))

        returned(ruby.ask(asked))

    return standin


# DSPy's own repr, by its predictors, not the dataclass's, which would print the server's state.
@dataclass(eq=False, repr=False)
class _Program(dspy.Module):
    """A Ruby program as DSPy calls one: each call asks Ruby with an example's inputs."""

    ruby: Ruby

    # A compile's teacher, whose calls ask the teacher's Ruby program.
    _teacher: bool | None = None

    # The program's Ruby source, which DSPy's optimizers read in place of a Python class's; a class for each program.
    ruby_source: ClassVar[str | None] = None

    def forward(self, **inputs: object) -> object:
        """Ask Ruby's program for its prediction on `inputs`, the calls of its parts served by this copy's own."""

        def asked(callback: int, request: int) -> ProgramCall:
            values = {name: conversion.value(item, name) for name, item in inputs.items()}

            return ProgramCall(
                id=callback,
                request=request,
                inputs=values,
                typed=conversion.typed(inputs),
                teacher=self._teacher,
                in_force=in_force(),
            )

        return returned(self.ruby.ask(asked, self))


def program(name: str, ruby: Ruby, *, teacher: bool | None, source: str | None) -> dspy.Module:
    """Give a module that calls Ruby's program back, its class named as the Ruby class and holding its source."""
    return cast("type[_Program]", type(name, (_Program,), {"ruby_source": source}))(ruby, teacher)


def source_code(module: dspy.Module) -> str:
    """Give the Ruby source a program's stand-in holds, else DSPy's own reading of a module's Python source."""
    return class_source(type(module)) if isinstance(module, _Program) else utils.get_dspy_source_code(module)


def class_source(cls: type[object]) -> str:
    """Give the Ruby source a program stand-in's class holds, else Python's own source of a class."""
    if not issubclass(cls, _Program):
        return inspect.getsource(cls)

    # As Python raises for a class it can't read: its own read searches this module, which may hold one of that name.
    if cls.ruby_source is None:
        message = "could not get source code"

        raise OSError(message)

    return cls.ruby_source


# Python's inspect, a program stand-in's class read as its Ruby source, as SIMBA reads a class (simba_utils.py:144).
INSPECT: Final = types.SimpleNamespace(**{**vars(inspect), "getsource": class_source})


def part(program: dspy.Module | None, component: str | None) -> dspy.Module | None:
    """Give the predictor a program's stand-in holds where a call's component names it; None where it holds none."""
    held: object = program
    names = [] if component is None else component.split(".")

    # By attributes, not named_predictors, so a frozen module's calls run its own (base_module.py:41-45).
    while names and held is not None and (held is program or type(held) is dspy.Module):
        held = vars(held).get(names.pop(0))

    return held if isinstance(held, dspy.Module) and type(held) is not dspy.Module else None


# The default of a tool stand-in's optional argument: DSPy's call left it out, and Ruby fills the one it declares.
LEFT_OUT: Final = object()


@dataclass(eq=False)
class _Answers(threading.local):
    """A Ruby tool asked by its stand-in, and its last answer on each thread, which the stand-in keeps in no local."""

    name: str
    ruby: Ruby

    # A compile's teacher's, whose calls ask the teacher's Ruby tool.
    teacher: bool | None
    _answer: Returned | BaseException | None = field(init=False, default=None)

    def standin(self) -> object:
        """Ask Ruby's tool, its code given the tool's arguments after `self` as its only other locals (see `tool`)."""
        if self.failed(locals()):
            raise self.error()

        return self.value()

    def failed(self, args: dict[str, object]) -> bool:
        """Ask Ruby's tool with the arguments DSPy's call gave, any left out dropped; whether its answer is raised."""
        given = {key: item for key, item in args.items() if item is not self and item is not LEFT_OUT}

        def asked(callback: int, request: int) -> ToolCall:
            values = {key: conversion.value(item, key) for key, item in given.items()}

            return ToolCall(
                id=callback,
                request=request,
                tool=self.name,
                args=values,
                typed=conversion.typed(given),
                teacher=self.teacher,
                in_force=in_force(),
            )

        self._answer = self.ruby.ask(asked)

        return isinstance(self._answer, BaseException)

    def error(self) -> BaseException:
        """Give what Ruby's answer stands for, to raise: an exception shows only its class and message, as Ruby's."""
        answer = cast("BaseException", self._answer)

        # What ends the request (Halted, Lost, RubyAbort) escapes DSPy's handlers as it is.
        if not isinstance(answer, Exception):
            return answer

        # A nested request's own exception reads as Ruby's DSPyError does: its class and scrubbed first line.
        described = str(answer) if type(answer) is RubyError else f"{type(answer).__name__}: {facts.scrub(str(answer))}"
        ruby_class, message = described.split(": ", 1)
        named = {"__module__": "builtins", "__traceback__": None}

        # Named as Ruby's class, and reading no traceback, so DSPy's text holds no path (utils/exceptions.py:297-299).
        return cast("type[RubyError]", type(ruby_class, (RubyError,), named))(message)

    def value(self) -> object:
        """Give what Ruby's tool returned."""
        return returned(cast("Returned", self._answer))

    # Shared, as a function is: GEPA deep-copies candidates (gepa_utils.py:209), and a thread-local cannot be pickled.
    def __deepcopy__(self, memo: dict[int, object]) -> Self:
        """Give itself, so a copy of its tool asks the same Ruby tool, its answers still each thread's own."""
        del memo

        return self


def tool(description: Tool, ruby: Ruby, *, teacher: bool | None = None) -> dspy.Tool:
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
    hints = {each.name: _annotation(each) for each in description.args if each.type is not None}
    described = {each.name: each.desc for each in description.args if each.desc is not None}

    # Each read by dspy.Tool, as a hand-written function's are (adapters/types/tool.py:155-163).
    function.__doc__ = description.desc
    function.__annotations__ = hints
    function.__defaults__ = tuple(LEFT_OUT for each in description.args[:positional] if not each.required) or None
    function.__kwdefaults__ = {
        each.name: LEFT_OUT for each in description.args[positional:] if not each.required
    } or None
    setattr(function, "__signature__", _signature(receiver, description.args, positional, hints))  # noqa: B010 - functions declare no such attribute.

    return dspy.Tool(types.MethodType(function, _Answers(name, ruby, teacher)), arg_desc=described or None)


@dataclass(frozen=True)
class Remaining:
    """A DummyLM's list as DSPy reads it, one answer a call: each the one at the index Ruby gives, which Ruby keeps."""

    answers: list[Values]
    ruby: Ruby

    # Whose Ruby side answers: the request that named the DummyLM, though a nested one calls, else the one calling.
    request: int | None

    def __iter__(self) -> Self:
        """Give itself, as an iterator does."""
        return self

    # Asked on the calling thread, so an acall's next blocks its event loop (clients/engines/dummy_engine.py:51-52).
    def __next__(self) -> dict[str, object]:
        """Ask Ruby for the index of the next answer not yet used, and give that answer; none left ends the list."""

        def asked(callback: int, calling: int) -> NextCall:
            return NextCall(id=callback, request=calling if self.request is None else self.request)

        index = returned(self.ruby.ask(asked))

        if index is None:
            raise StopIteration

        # A Boolean is an int to Python, so answers[True] would be answers[1].
        if isinstance(index, bool) or not isinstance(index, int) or not 0 <= index < len(self.answers):
            message = f"Ruby gave {index!r}, which is no index of the {len(self.answers)} answers"

            raise IndexError(message)

        return dict(self.answers[index])


def returned(outcome: Returned | BaseException) -> object:
    """Give what Ruby's code returned, DSPy's types in it as such, a Prediction for outputs; else raise its error."""
    if isinstance(outcome, BaseException):
        raise outcome

    if outcome.prediction is None:
        return conversion.retyped(outcome.value, outcome.typed)

    return dspy.Prediction(**cast("dict[str, object]", conversion.retyped(outcome.prediction, outcome.typed)))


# A name Python cannot take, as a Ruby one may be (`from`, an anonymous `*`), goes by its place.
def _parameter(described: Parameter, index: int) -> inspect.Parameter:
    name = described.name or ""
    taken = name if name.isidentifier() and not keyword.iskeyword(name) else f"_{index}"
    default = None if described.kind in {"opt", "key"} else inspect.Parameter.empty

    return inspect.Parameter(taken, KINDS[described.kind], default=default)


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


def _annotation(arg: ToolArg) -> object:
    conversion.refuse_unwritten(arg)

    # Parsed by DSPy's own signature parser, as a signature's field types are, its declared types bound by name.
    signature = dspy.make_signature(f"value: {arg.type} -> output", custom_types=conversion.declared_types([arg]))

    return signature.fields["value"].annotation
