"""Stand-ins for Ruby's callables: a metric, a program and a tool DSPy reads with its own code, each asking Ruby."""

import inspect
import logging
import traceback
import types
from collections.abc import Callable
from typing import Any, Literal, Optional

import dspy
import pytest
from dspy.propose import utils

from dspy_rb.server import build, conversion, standins
from dspy_rb.server.ruby import Ruby, RubyError
from dspy_rb.server.traffic import Traffic
from dspy_rb.wire.shapes import (
    LM,
    Callback,
    CustomType,
    Example,
    InForce,
    JsonValue,
    MetricCall,
    NextCall,
    Parameter,
    ProgramCall,
    Raised,
    Returned,
    RubyFailure,
    RubyMetric,
    RubyProgram,
    Tool,
    ToolArg,
    ToolCall,
    TraceStep,
)
from tests.support.asking import REQUEST, asked
from tests.support.peer import Peer, unserved
from tests.support.programs import part

EXAMPLE = dspy.Example(question="?", answer="Paris").with_inputs("question")


# A Ruby metric taking an example and a prediction, as `def exact(example, prediction)`.
EXACT = RubyMetric(
    ruby="exact",
    parameters=[Parameter(name="example", kind="req"), Parameter(name="prediction", kind="req")],
)


def scored(peer: Peer, answer: Returned | Raised) -> tuple[Callback, object]:
    """Score EXAMPLE through a metric stand-in named `exact`, Ruby answering `answer`."""
    ruby = Ruby(peer.channel, Traffic(), serve=unserved)
    metric = standins.metric(EXACT, ruby)

    return asked(ruby, peer, lambda: metric(EXAMPLE, dspy.Prediction(answer="Paris")), answer)


def test_a_metric_is_a_function_named_as_ruby_names_it(peer: Peer) -> None:
    metric = standins.metric(RubyMetric(ruby="<lambda>", parameters=[]), Ruby(peer.channel, Traffic(), serve=unserved))

    assert isinstance(metric, types.FunctionType)
    assert (metric.__name__, metric.__qualname__) == ("<lambda>", "<lambda>")


def test_a_metric_takes_the_ruby_metrics_parameters_so_dspys_checks_bind_what_ruby_would(peer: Peer) -> None:
    every = RubyMetric(
        ruby="m",
        parameters=[
            Parameter(name="example", kind="req"),
            Parameter(name="from", kind="opt"),
            Parameter(name="*", kind="rest"),
            Parameter(name="strict", kind="keyreq"),
            Parameter(name="by", kind="key"),
            Parameter(name="options", kind="keyrest"),
        ],
    )
    ruby = Ruby(peer.channel, Traffic(), serve=unserved)
    exact = standins.metric(EXACT, ruby)

    assert str(inspect.signature(standins.metric(every, ruby))) == "(example, _1=None, *_2, strict, by=None, **options)"
    assert inspect.signature(standins.metric(RubyMetric(ruby="m", parameters=every.parameters[2:3]), ruby)).bind(
        *[None] * 5,
    )

    # GEPA's own check (dspy/teleprompt/gepa/gepa.py:435), and Python's own error for a call made with three.
    with pytest.raises(TypeError, match="too many positional arguments"):
        inspect.signature(exact).bind(*[None] * 5)

    with pytest.raises(TypeError, match="too many positional arguments"):
        exact(EXAMPLE, dspy.Prediction(), None)


def test_a_metric_asks_ruby_with_the_example_and_the_outputs_and_gives_its_value(peer: Peer) -> None:
    callback, outcome = scored(peer, Returned(id=1, value=True))

    assert callback == MetricCall(
        id=1,
        request=7,
        given=2,
        example=Example(record={"question": "?", "answer": "Paris"}, input_keys=["question"]),
        prediction={"answer": "Paris"},
    )
    assert outcome is True


def test_a_metric_passes_dspys_count_the_trace_by_named_steps_and_none_for_a_prediction(peer: Peer) -> None:
    ruby = Ruby(peer.channel, Traffic(), serve=unserved)
    named, unnamed = dspy.Predict("question -> answer"), dspy.Predict("question -> answer")
    rest = RubyMetric(ruby="m", parameters=[Parameter(name="arguments", kind="rest")])
    steps = [
        (named, {"question": "?"}, dspy.Prediction(answer="Paris")),
        (unnamed, {"question": "!"}, dspy.Prediction()),
    ]

    setattr(named, conversion.NAMED, "answer")

    callback, _ = asked(ruby, peer, lambda: standins.metric(rest, ruby)(EXAMPLE, None, steps), Returned(id=1, value=1))

    assert isinstance(callback, MetricCall)
    assert (callback.given, callback.prediction) == (3, None)
    assert callback.trace == [
        TraceStep(predictor="answer", inputs={"question": "?"}, outputs={"answer": "Paris"}),
        TraceStep(inputs={"question": "!"}, outputs={}),
    ]


def test_a_metric_gives_rubys_prediction_as_dspys_and_raises_rubys_error(peer: Peer) -> None:
    _, predicted = scored(peer, Returned(id=1, prediction={"score": 0.5, "feedback": "half"}))

    assert isinstance(predicted, dspy.Prediction)
    assert (predicted.score, predicted.feedback, 1.0 + predicted) == (0.5, "half", 1.5)

    _, raised = scored(peer, Raised(id=2, error=RubyFailure(ruby_class="ArgumentError", message="no", fatal=False)))

    assert isinstance(raised, RubyError)
    assert str(raised) == "ArgumentError: no"


def test_a_metric_asked_outside_a_request_raises(peer: Peer) -> None:
    metric = standins.metric(EXACT, Ruby(peer.channel, Traffic(), serve=unserved))

    with pytest.raises(RuntimeError, match="only while a request is served"):
        metric(EXAMPLE, dspy.Prediction(answer="x"))


def test_a_program_is_a_module_of_a_class_named_as_rubys_shown_by_its_predictors(peer: Peer) -> None:
    program = standins.program("Answering", Ruby(peer.channel, Traffic(), serve=unserved), teacher=None, source=None)
    answer = dspy.Predict("question -> answer")

    # A part at its name, as the stand-in holds each of Ruby's.
    vars(program)["answer"] = answer

    assert isinstance(program, dspy.Module)
    assert type(program).__name__ == "Answering"

    # As DSPy prints a module, which BootstrapFewShotWithOptuna does with its best (teleprompt_optuna.py:88).
    assert repr(program) == f"answer = {answer!r}"


def test_a_program_asks_ruby_with_an_examples_inputs_and_gives_its_prediction(peer: Peer) -> None:
    ruby = Ruby(peer.channel, Traffic(), serve=unserved)
    program = standins.program("Answering", ruby, teacher=None, source=None)
    callback, predicted = asked(ruby, peer, lambda: program(question="?"), Returned(id=1, prediction={"a": 1}))

    assert callback == ProgramCall(id=1, request=7, inputs={"question": "?"})
    assert isinstance(predicted, dspy.Prediction)
    assert predicted.a == 1


def test_a_programs_class_reads_as_the_ruby_it_holds_else_as_python_reads_a_class(peer: Peer) -> None:
    ruby = Ruby(peer.channel, Traffic(), serve=unserved)
    held = standins.program("Answering", ruby, teacher=None, source="class Answering")
    other = standins.program("Answering", ruby, teacher=None, source="class Other")

    # Named as one of this module's classes, which Python's own read of it would give.
    unheld = standins.program("Remaining", ruby, teacher=None, source=None)
    plain = dspy.Predict("question -> answer")

    assert [standins.source_code(held), standins.INSPECT.getsource(type(other))] == ["class Answering", "class Other"]
    assert standins.source_code(plain) == utils.get_dspy_source_code(plain)
    assert standins.INSPECT.getsource(dspy.Predict) == inspect.getsource(dspy.Predict)

    # So DSPy goes on without it, as for a Python class it can't read (grounded_proposer.py:284-291, simba.py:283-295).
    for read in (lambda: standins.source_code(unheld), lambda: standins.INSPECT.getsource(type(unheld))):
        with pytest.raises(OSError, match="could not get source code"):
            read()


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

# A Literal's name in an annotation, as Ruby writes one.
KIND = "Decision_" + "c" * 64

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
            ToolArg(
                name="kind",
                type=KIND,
                required=False,
                default="single",
                custom_types={KIND: CustomType(kind="Literal", options=["single", "double"])},
            ),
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
    assert viewed(standins.tool(RECEIVERS, ruby)) == viewed(dspy.Tool(receivers))


def test_a_react_over_a_stand_in_deep_copies_as_one_over_a_function_does(
    peer: Peer,
    ruby: Ruby,
    caplog: pytest.LogCaptureFixture,
) -> None:
    react = dspy.ReAct("question -> answer", tools=[standins.tool(DESCRIBED[0], ruby)])

    with caplog.at_level(logging.WARNING):
        copied = react.deepcopy()

    tool = copied.tools["get_weather"]
    callback, outcome = asked(ruby, peer, lambda: tool(city="Paris"), Returned(id=1, value="sunny"))

    assert caplog.records == []
    assert (tool is react.tools["get_weather"], viewed(tool)) == (False, viewed(react.tools["get_weather"]))
    assert (callback, outcome) == (ToolCall(id=1, request=7, tool="get_weather", args={"city": "Paris"}), "sunny")


def test_a_tools_stand_in_departs_from_its_function_for_each_mistake(ruby: Ruby) -> None:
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


def test_a_tool_gives_rubys_prediction_as_dspys_own(peer: Peer, ruby: Ruby) -> None:
    tool = standins.tool(DESCRIBED[0], ruby)
    answer = Returned(id=1, prediction={"verdict": "Sunny", "confidence": 0.9})
    _, outcome = asked(ruby, peer, lambda: tool(city="Paris"), answer)

    assert isinstance(outcome, dspy.Prediction)
    assert str(outcome) == str(dspy.Prediction(verdict="Sunny", confidence=0.9))


# A Ruby error's message, and what DSPy shows the model for it: the class alone for an empty one.
SHOWN = [("unknown ticket 42", "ArgumentError: unknown ticket 42\n"), ("", "ArgumentError\n")]


@pytest.mark.parametrize(("message", "shown"), SHOWN)
def test_a_tools_ruby_error_shows_dspy_its_ruby_class_and_message_alone(
    peer: Peer,
    ruby: Ruby,
    message: str,
    shown: str,
) -> None:
    tool = standins.tool(DESCRIBED[0], ruby)
    failure = RubyFailure(ruby_class="ArgumentError", message=message, fatal=False)
    _, raised = asked(ruby, peer, lambda: tool(city="Paris"), Raised(id=1, error=failure))

    assert isinstance(raised, RubyError)

    # As DSPy formats a tool's error for the model (dspy/utils/exceptions.py:297-299).
    assert "".join(traceback.format_exception(raised, limit=5)) == shown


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
    assert missing(standins.tool(DESCRIBED[0], ruby)) == missing(hand_written(get_weather))
    assert missing(standins.tool(DESCRIBED[2], ruby), name="Ann") == missing(hand_written(book_room), name="Ann")
    assert missing(standins.tool(LATER, ruby), first="b") == missing(dspy.Tool(later), first="b")
    assert (
        missing(dspy.Tool(later), first="b")[1]
        == "TypeError: later() missing 1 required keyword-only argument: 'second'"
    )


def test_a_programs_part_is_found_by_a_calls_component_through_its_modules_a_frozen_ones_too(ruby: Ruby) -> None:
    parts = [part("inner.answer", "chain_of_thought"), part("first", "predict")]
    made = build.program(RubyProgram(ruby="P", parts=parts, compiled_modules=["inner"]), ruby, lms=None)
    found = [standins.part(made, component) for component in ["inner.answer.predict", "first", "inner", "ruby", "no.x"]]

    assert found == [vars(vars(made)["inner"])["answer"], vars(made)["first"], None, None, None]
    assert standins.part(None, "first") is None


ANSWERS: list[dict[str, JsonValue]] = [{"category": "bug"}, {"category": "billing"}]


def test_a_dummy_lms_answers_are_each_the_one_at_the_index_ruby_gives_asked_by_the_request_that_named_it(
    peer: Peer,
    ruby: Ruby,
) -> None:
    remaining = standins.Remaining(ANSWERS, ruby, 3)
    callback, answer = asked(ruby, peer, lambda: next(remaining), Returned(id=1, value=1))
    _, ended = asked(ruby, peer, lambda: next(remaining, "none left"), Returned(id=2, value=None))

    assert callback == NextCall(id=1, request=3)
    assert (answer, ended) == ({"category": "billing"}, "none left")


@pytest.mark.parametrize("index", [True, -1, 2])
def test_a_dummy_lms_answers_refuse_what_is_no_index_of_theirs(peer: Peer, ruby: Ruby, index: JsonValue) -> None:
    remaining = standins.Remaining(ANSWERS, ruby, REQUEST)
    _, refused = asked(ruby, peer, lambda: next(remaining), Returned(id=1, value=index))

    assert isinstance(refused, IndexError)
    assert str(refused) == f"Ruby gave {index!r}, which is no index of the 2 answers"


def test_dspys_lm_in_force_is_described_as_ruby_built_it_with_dspys_changes_since_and_never_its_key(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setenv("SPEC_KEY", "sk-spec-only-key")
    described = LM(model="openai/gpt-4.1-mini", options={"temperature": 0.0}, api_key_env="SPEC_KEY")
    built = build.lm(described)

    def seen(lm: dspy.BaseLM) -> InForce | None:
        with dspy.context(lm=lm):
            return standins.in_force()

    copied = seen(built.copy(rollout_id=1, temperature=1.0))

    assert copied == InForce(lm=described, changes={"temperature": 1.0, "rollout_id": 1})
    assert [seen(built.copy(temperature=None)), seen(dspy.LM("openai/gpt-4.1-mini"))] == [None, None]
    assert seen(built.copy(api_key="sk-spec-other-key")) is None
