"""The gate: no model call starts for a stopped request, and nothing a later callback started is left open."""

from typing import override

import dspy
import pytest
from dspy.utils.callback import BaseCallback

from dspy_rb.server import traffic
from dspy_rb.server.gate import Gate
from dspy_rb.server.traffic import Exchange
from tests.support.engine import Engine, Meter, lm


def answered(exchange: Exchange, engine: Engine, meter: Meter) -> str:
    """Answer a question as the request of `exchange`, the gate first and the host's meter after it."""
    with dspy.context(lm=lm(engine), adapter=dspy.ChatAdapter(), callbacks=[Gate(), meter], **{traffic.KEY: exchange}):
        return str(dspy.Predict("question -> answer")(question="?").answer)


def test_a_stopped_request_sends_nothing_and_leaves_no_later_callback_open() -> None:
    """The gate raises before the call and before any later callback's start, so nothing waits for an end."""
    engine = Engine()
    meter = Meter()

    with pytest.raises(traffic.Halted):
        answered(Exchange(2, parent=Exchange(1, cancelled=True)), engine, meter)

    assert (engine.requests, meter.starts, meter.ends) == ([], [], [])


def test_a_live_request_passes_the_gate() -> None:
    """A request whose chain is live makes its call, and the meter sees it start and end."""
    engine = Engine(answers={"answer": "Paris"})
    meter = Meter()

    assert answered(Exchange(2, parent=Exchange(1)), engine, meter) == "Paris"
    assert (len(engine.requests), meter.starts) == (1, meter.ends)


def test_a_hosts_guarded_callback_shows_as_the_hosts_own() -> None:
    """DSPy's warning for a failing hook names its callback (utils/callback.py:337), so a guard shows as its host."""

    class Shown(BaseCallback):
        """A host's callback with a text of its own."""

        @override
        def __str__(self) -> str:
            """Name the host's meter."""
            return "the host's meter"

    host = Shown()
    guarded = Gate().guarded(host)

    assert (repr(guarded), str(guarded), f"{guarded}") == (repr(host), str(host), "the host's meter")
