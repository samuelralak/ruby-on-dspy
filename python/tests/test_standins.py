"""Stand-ins for Ruby's callables: a metric and a program DSPy reads with its own code, each asking Ruby."""

import threading
import types
from collections.abc import Callable

import dspy
import pytest

from dspy_rb.server import standins, traffic
from dspy_rb.server.ruby import Ruby, RubyError
from dspy_rb.server.traffic import Exchange, Traffic
from dspy_rb.wire.shapes import Callback, Example, MetricCall, Pooled, ProgramCall, Raised, Returned, RubyFailure
from tests.support import Peer

EXAMPLE = dspy.Example(question="?", answer="Paris").with_inputs("question")


def unserved(request: Pooled, exchange: Exchange) -> None:
    """Serve no nested request, since no test here makes one."""
    del request, exchange


def asked(ruby: Ruby, peer: Peer, call: Callable[[], object], answer: Returned | Raised) -> tuple[Callback, object]:
    """Make `call` as request 7's code, Ruby answering `answer`: what Ruby was asked, and what it gave or raised."""
    outcome: list[object] = []

    def run() -> None:
        with dspy.context(**{traffic.KEY: Exchange(7)}):
            try:
                outcome.append(call())
            except RubyError as error:
                outcome.append(error)

    thread = threading.Thread(target=run, daemon=True)

    thread.start()
    callback = peer.reply()

    assert isinstance(callback, MetricCall | ProgramCall)

    ruby.deliver(callback.id, answer)
    thread.join(5)

    return callback, outcome[0]


def scored(peer: Peer, answer: Returned | Raised) -> tuple[Callback, object]:
    """Score EXAMPLE through a metric stand-in named `exact`, Ruby answering `answer`."""
    ruby = Ruby(peer.channel, Traffic(), serve=unserved)
    metric = standins.metric(ruby, "exact")

    return asked(ruby, peer, lambda: metric(EXAMPLE, dspy.Prediction(answer="Paris")), answer)


def test_a_metric_is_a_function_named_as_ruby_names_it(peer: Peer) -> None:
    """DSPy names a table's column after a function's own name, so the stand-in is one, named as Ruby says."""
    metric = standins.metric(Ruby(peer.channel, Traffic(), serve=unserved), "<lambda>")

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
    metric = standins.metric(Ruby(peer.channel, Traffic(), serve=unserved), "exact")

    with pytest.raises(RuntimeError, match="only while a request is served"):
        metric(EXAMPLE, dspy.Prediction(answer="x"))


def test_a_program_is_a_module_of_a_class_named_as_rubys(peer: Peer) -> None:
    """DSPy calls it as any program, and a host's callbacks see the Ruby class's name."""
    program = standins.program(Ruby(peer.channel, Traffic(), serve=unserved), "Answering")

    assert isinstance(program, dspy.Module)
    assert type(program).__name__ == "Answering"


def test_a_program_asks_ruby_with_an_examples_inputs_and_gives_its_prediction(peer: Peer) -> None:
    """Ruby is asked with the example's inputs alone, and its prediction comes back as DSPy's own."""
    ruby = Ruby(peer.channel, Traffic(), serve=unserved)
    program = standins.program(ruby, "Answering")
    callback, predicted = asked(ruby, peer, lambda: program(question="?"), Returned(id=1, prediction={"a": 1}))

    assert callback == ProgramCall(id=1, request=7, inputs={"question": "?"})
    assert isinstance(predicted, dspy.Prediction)
    assert predicted.a == 1
