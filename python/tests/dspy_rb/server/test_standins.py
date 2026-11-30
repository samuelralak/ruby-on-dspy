"""Stand-ins for Ruby's callables: a metric, a program and a tool DSPy reads with its own code, each asking Ruby."""

import logging
import traceback
import types
from collections.abc import Callable
from typing import Any, Literal, Optional

import dspy
import pytest

from dspy_rb.server import standins
from dspy_rb.server.ruby import Ruby, RubyError
from dspy_rb.server.traffic import Traffic
from dspy_rb.wire.shapes import (
    Callback,
    Example,
    JsonValue,
    MetricCall,
    NextCall,
    ProgramCall,
    Raised,
    Returned,
    RubyFailure,
    Tool,
    ToolArg,
    ToolCall,
)
from tests.support.peer import Peer, asked, unserved

EXAMPLE = dspy.Example(question="?", answer="Paris").with_inputs("question")


def scored(peer: Peer, answer: Returned | Raised) -> tuple[Callback, object]:
    """Score EXAMPLE through a metric stand-in named `exact`, Ruby answering `answer`."""
    ruby = Ruby(peer.channel, Traffic(), serve=unserved)
    metric = standins.metric("exact", ruby)

    return asked(ruby, peer, lambda: metric(EXAMPLE, dspy.Prediction(answer="Paris")), answer)


def test_a_metric_is_a_function_named_as_ruby_names_it(peer: Peer) -> None:
    """DSPy names a table's column after a function's own name, so the stand-in is one, named as Ruby says."""
    metric = standins.metric("<lambda>", Ruby(peer.channel, Traffic(), serve=unserved))

    assert isinstance(metric, types.FunctionType)
    assert (metric.__name__, metric.__qualname__) == ("<lambda>", "<lambda>")


def test_a_metric_asks_ruby_with_the_example_and_the_outputs_and_gives_its_value(peer: Peer) -> None:
    """Ruby is asked about the example, its input keys kept, and the outputs; its value comes back as it is."""
    callback, outcome = scored(peer, Returned(id=1, value=True))

    assert callback == MetricCall(
        id=1,
        request=7,
        example=Example(record={"question": "?", "answer": "Paris"}, input_keys=["question"]),
        prediction={"answer": "Paris"},
    )
    assert outcome is True


def test_a_metric_gives_rubys_prediction_as_dspys_and_raises_rubys_error(peer: Peer) -> None:
    """A prediction Ruby returned is DSPy's Prediction, which DSPy sums by its score; Ruby's error is raised."""
    _, predicted = scored(peer, Returned(id=1, prediction={"score": 0.5, "feedback": "half"}))

    assert isinstance(predicted, dspy.Prediction)
    assert (predicted.score, predicted.feedback, 1.0 + predicted) == (0.5, "half", 1.5)

    _, raised = scored(peer, Raised(id=2, error=RubyFailure(ruby_class="ArgumentError", message="no", fatal=False)))

    assert isinstance(raised, RubyError)
    assert str(raised) == "ArgumentError: no"


def test_a_metric_asked_outside_a_request_raises(peer: Peer) -> None:
    """A stand-in runs only inside a request DSPy serves, whose exchange its callback names."""
    metric = standins.metric("exact", Ruby(peer.channel, Traffic(), serve=unserved))

    with pytest.raises(RuntimeError, match="only while a request is served"):
        metric(EXAMPLE, dspy.Prediction(answer="x"))


def test_a_program_is_a_module_of_a_class_named_as_rubys(peer: Peer) -> None:
    """DSPy calls it as any program, and a host's callbacks see the Ruby class's name."""
    program = standins.program("Answering", Ruby(peer.channel, Traffic(), serve=unserved))

    assert isinstance(program, dspy.Module)
    assert type(program).__name__ == "Answering"


def test_a_program_asks_ruby_with_an_examples_inputs_and_gives_its_prediction(peer: Peer) -> None:
    """Ruby is asked with the example's inputs alone, and its prediction comes back as DSPy's own."""
    ruby = Ruby(peer.channel, Traffic(), serve=unserved)
    program = standins.program("Answering", ruby)
    callback, predicted = asked(ruby, peer, lambda: program(question="?"), Returned(id=1, prediction={"a": 1}))

    assert callback == ProgramCall(id=1, request=7, inputs={"question": "?"})
    assert isinstance(predicted, dspy.Prediction)
    assert predicted.a == 1


def get_weather(city: str) -> str:
    """Get the current weather for a city."""
    return city


def search_docs(query: str, k: int = 3) -> list[str]:
    """Search the docs; returns the top k passages."""
    return [query] * k


def book_room(  # noqa: PLR0913 - a tool of many arguments, as a user writes one.
    name: str,
    nights: int,
    smoking: bool = False,  # noqa: FBT001, FBT002 - a tool's flag, as the model passes it.
    note: Optional[str] = None,  # noqa: UP045 - the form DSPy parses Ruby's Optional[...] into.
    tags: list[str] = [],  # noqa: B006 - a default as a user writes it, never changed here.
    rate: float = 1.5,
    kind: Literal["single", "double"] = "single",
    prefs: dict[str, int] = {},  # noqa: B006 - as above.
) -> str:
    """Book a hotel room.

    Use it once the guest has confirmed."""  # noqa: D209 - the raw text its description gives, closing quotes included.
    del nights, smoking, note, tags, rate, kind, prefs

    return name


def what_time() -> str:
    """Tell the time now."""
    return "noon"


# Hinted Any, which DSPy reads exactly as no hint (adapters/types/tool.py:165).
def untyped(x: Any, y: Any = 2) -> object:  # noqa: ANN401 - an argument of any type, as the model passes it.
    """Echo what it is given."""
    return x, y


HAND: list[Callable[..., object]] = [get_weather, search_docs, book_room, what_time, untyped]

# The same tools as Ruby describes them: each argument's type as DSPy parses a signature's, its default, its place.
DESCRIBED = [
    Tool(
        name="get_weather",
        desc="Get the current weather for a city.",
        args=[ToolArg(name="city", type="str", required=True)],
    ),
    Tool(
        name="search_docs",
        desc="Search the docs; returns the top k passages.",
        args=[
            ToolArg(name="query", type="str", required=True),
            ToolArg(name="k", type="int", desc="how many passages", required=False, default=3),
        ],
    ),
    Tool(
        name="book_room",
        desc="Book a hotel room.\n\n    Use it once the guest has confirmed.",
        args=[
            ToolArg(name="name", type="str", required=True),
            ToolArg(name="nights", type="int", required=True),
            ToolArg(name="smoking", type="bool", required=False, default=False),
            ToolArg(name="note", type="Optional[str]", required=False),
            ToolArg(name="tags", type="list[str]", required=False, default=[]),
            ToolArg(name="rate", type="float", required=False, default=1.5),
            ToolArg(name="kind", type='Literal["single", "double"]', required=False, default="single"),
            ToolArg(name="prefs", type="dict[str, int]", required=False, default={}),
        ],
    ),
    Tool(name="what_time", desc="Tell the time now.", args=[]),
    Tool(
        name="untyped",
        desc="Echo what it is given.",
        args=[ToolArg(name="x", required=True), ToolArg(name="y", required=False, default=2)],
    ),
]


def viewed(tool: dspy.Tool) -> tuple[object, ...]:
    """Give what DSPy reads of a tool: its name, description, arguments' schema and types, and the text ReAct shows."""
    return (tool.name, tool.desc, tool.args, repr(tool.arg_types), tool.has_kwargs, str(tool))


def hand_written(function: Callable[..., object]) -> dspy.Tool:
    """Give DSPy's Tool for a function, as a Python user makes it, search_docs's argument described."""
    return dspy.Tool(function, arg_desc={"k": "how many passages"} if function is search_docs else None)


def test_a_tools_stand_in_reads_to_dspy_as_the_function_it_stands_for(ruby: Ruby) -> None:
    """Five tools, every kind of argument among them: DSPy reads each stand-in as it reads the function."""
    assert [viewed(standins.tool(each, ruby)) for each in DESCRIBED] == [viewed(hand_written(each)) for each in HAND]


def receivers(self: str, _self: int = 1) -> object:
    """Take arguments named as a method's receiver."""
    return self, _self


RECEIVERS = Tool(
    name="receivers",
    desc="Take arguments named as a method's receiver.",
    args=[
        ToolArg(name="self", type="str", required=True),
        ToolArg(name="_self", type="int", required=False, default=1),
    ],
)


def test_a_tools_arguments_named_as_a_receiver_read_as_the_functions_own(ruby: Ruby) -> None:
    """The stand-in's own receiver takes a name no argument has, so arguments named self and _self read as DSPy's."""
    assert viewed(standins.tool(RECEIVERS, ruby)) == viewed(dspy.Tool(receivers))


def test_a_react_over_a_stand_in_deep_copies_as_one_over_a_function_does(
    peer: Peer,
    ruby: Ruby,
    caplog: pytest.LogCaptureFixture,
) -> None:
    """GEPA deep-copies the program it tunes: a stand-in copies with no warning, and its copy asks the same Ruby."""
    react = dspy.ReAct("question -> answer", tools=[standins.tool(DESCRIBED[0], ruby)])

    with caplog.at_level(logging.WARNING):
        copied = react.deepcopy()

    tool = copied.tools["get_weather"]
    callback, outcome = asked(ruby, peer, lambda: tool(city="Paris"), Returned(id=1, value="sunny"))

    assert caplog.records == []
    assert (tool is react.tools["get_weather"], viewed(tool)) == (False, viewed(react.tools["get_weather"]))
    assert (callback, outcome) == (ToolCall(id=1, request=7, tool="get_weather", args={"city": "Paris"}), "sunny")


def test_a_tools_stand_in_departs_from_its_function_for_each_mistake(ruby: Ruby) -> None:
    """A default left out, an int sent as a float, arguments reordered, the description cleaned: each reads apart."""
    search, book = DESCRIBED[1], DESCRIBED[2]
    mistakes = [
        Tool(name=search.name, desc=search.desc, args=[search.args[0], ToolArg(name="k", type="int", required=True)]),
        Tool(
            name=search.name,
            desc=search.desc,
            args=[search.args[0], ToolArg(name="k", type="float", required=False, default=3)],
        ),
        Tool(name=search.name, desc=search.desc, args=search.args[::-1]),
        Tool(name=book.name, desc="Book a hotel room.\n\nUse it once the guest has confirmed.", args=book.args),
    ]
    hands: list[Callable[..., object]] = [search_docs, search_docs, search_docs, book_room]

    assert [
        viewed(standins.tool(each, ruby)) != viewed(hand_written(hand))
        for each, hand in zip(mistakes, hands, strict=True)
    ] == [True] * 4


def test_a_tool_asks_ruby_with_the_arguments_dspy_parsed_and_gives_its_value(peer: Peer, ruby: Ruby) -> None:
    """DSPy parses the model's arguments first, a float for an int among them; Ruby's value comes back as it is."""
    tool = standins.tool(DESCRIBED[1], ruby)
    callback, outcome = asked(ruby, peer, lambda: tool(query="tides", k=2.0), Returned(id=1, value=["a", "b"]))

    assert callback == ToolCall(id=1, request=7, tool="search_docs", args={"query": "tides", "k": 2})
    assert outcome == ["a", "b"]


def test_a_tool_asks_ruby_with_only_the_arguments_dspys_call_gave(peer: Peer, ruby: Ruby) -> None:
    """An argument the model leaves out stays out, for Ruby to fill with the default it declares."""
    tool = standins.tool(DESCRIBED[1], ruby)
    callback, _ = asked(ruby, peer, lambda: tool(query="tides"), Returned(id=1, value=[]))

    assert callback == ToolCall(id=1, request=7, tool="search_docs", args={"query": "tides"})


def test_a_tool_gives_rubys_prediction_as_dspys_own(peer: Peer, ruby: Ruby) -> None:
    """A prediction a Ruby tool returned is DSPy's Prediction, as a Python tool's own would be."""
    tool = standins.tool(DESCRIBED[0], ruby)
    answer = Returned(id=1, prediction={"verdict": "Sunny", "confidence": 0.9})
    _, outcome = asked(ruby, peer, lambda: tool(city="Paris"), answer)

    assert isinstance(outcome, dspy.Prediction)
    assert str(outcome) == str(dspy.Prediction(verdict="Sunny", confidence=0.9))


def test_a_tools_error_is_raised_in_its_own_frame_named_as_the_tool(peer: Peer, ruby: Ruby) -> None:
    """The traceback DSPy shows the model has a function's frames, the last named as the tool, and Ruby's message."""
    tool = standins.tool(DESCRIBED[0], ruby)
    failure = RubyFailure(ruby_class="ArgumentError", message="no such city", fatal=False)
    _, raised = asked(ruby, peer, lambda: tool(city="Nowhere"), Raised(id=1, error=failure))

    assert isinstance(raised, RubyError)

    def raising(city: str) -> str:
        message = f"ArgumentError: no such city {city}"

        raise RubyError(message)

    raising.__name__ = "get_weather"
    hand: list[str] = []

    try:
        dspy.Tool(raising)(city="Nowhere")
    except RubyError as error:
        hand = [frame.name for frame in traceback.extract_tb(error.__traceback__)]

    assert [frame.name for frame in traceback.extract_tb(raised.__traceback__)][-3:] == [*hand[-3:-1], "get_weather"]


def later(first: str = "a", *, second: int) -> object:
    """Take a required argument after a default, as Python takes one only by keyword."""
    return first, second


LATER = Tool(
    name="later",
    desc="Take a required argument after a default, as Python takes one only by keyword.",
    args=[
        ToolArg(name="first", type="str", required=False, default="a"),
        ToolArg(name="second", type="int", required=True),
    ],
)


def missing(tool: dspy.Tool, **args: object) -> tuple[list[str], str]:
    """Call `tool` as DSPy calls it, an argument left out: the traceback's frames and the error DSPy shows the model."""
    try:
        tool(**args)
    except TypeError as error:
        return [frame.name for frame in traceback.extract_tb(error.__traceback__)], f"{type(error).__name__}: {error}"

    return [], "no error"


def test_a_tool_called_without_an_argument_fails_with_pythons_own_error_as_its_function_does(ruby: Ruby) -> None:
    """DSPy calls a tool with the model's arguments alone, so one left out is Python's TypeError, in DSPy's frame."""
    assert missing(standins.tool(DESCRIBED[0], ruby)) == missing(hand_written(get_weather))
    assert missing(standins.tool(DESCRIBED[2], ruby), name="Ann") == missing(hand_written(book_room), name="Ann")
    assert missing(standins.tool(LATER, ruby), first="b") == missing(dspy.Tool(later), first="b")
    assert (
        missing(dspy.Tool(later), first="b")[1]
        == "TypeError: later() missing 1 required keyword-only argument: 'second'"
    )


ANSWERS: list[dict[str, JsonValue]] = [{"category": "bug"}, {"category": "billing"}]


def test_a_dummy_lms_answers_are_each_the_one_at_the_index_ruby_gives_none_ending_them(peer: Peer, ruby: Ruby) -> None:
    """Each next asks Ruby for the index of the answer not yet used; none left ends the answers, as DSPy's list does."""
    remaining = standins.Remaining(ANSWERS, ruby)
    callback, answer = asked(ruby, peer, lambda: next(remaining), Returned(id=1, value=1))
    _, ended = asked(ruby, peer, lambda: next(remaining, "none left"), Returned(id=2, value=None))

    assert callback == NextCall(id=1, request=7)
    assert (answer, ended) == ({"category": "billing"}, "none left")


@pytest.mark.parametrize("index", [True, -1, 2])
def test_a_dummy_lms_answers_refuse_what_is_no_index_of_theirs(peer: Peer, ruby: Ruby, index: JsonValue) -> None:
    """A Boolean, a negative or an index past the answers is refused, naming it, where Python would give an answer."""
    _, refused = asked(ruby, peer, lambda: next(standins.Remaining(ANSWERS, ruby)), Returned(id=1, value=index))

    assert isinstance(refused, IndexError)
    assert str(refused) == f"Ruby gave {index!r}, which is no index of the 2 answers"
