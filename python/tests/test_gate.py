"""The gate: no model call starts for a stopped request, and nothing a later callback started is left open."""

from dataclasses import dataclass, field

import dspy
import pytest
from dspy.utils.callback import BaseCallback

from dspy_rb.server import traffic
from dspy_rb.server.gate import Gate
from dspy_rb.server.ruby import Cancelled
from dspy_rb.server.traffic import Exchange
from tests.support import Engine, lm


@dataclass
class Meter(BaseCallback):
    """A host's callback that counts the model calls it saw start and end."""

    starts: list[str] = field(default_factory=list[str])
    ends: list[str] = field(default_factory=list[str])

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Note the call's start."""
        del instance, inputs
        self.starts.append(call_id)

    def on_lm_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None:
        """Note the call's end."""
        del outputs, exception
        self.ends.append(call_id)


def answered(exchange: Exchange, engine: Engine, meter: Meter) -> str:
    """Answer a question as the request of `exchange`, the gate first and the host's meter after it."""
    with dspy.context(lm=lm(engine), adapter=dspy.ChatAdapter(), callbacks=[Gate(), meter], **{traffic.KEY: exchange}):
        return str(dspy.Predict("question -> answer")(question="?").answer)


def test_a_stopped_request_sends_nothing_and_leaves_no_later_callback_open() -> None:
    """The gate raises before the call and before any later callback's start, so nothing waits for an end."""
    engine = Engine()
    meter = Meter()

    with pytest.raises(Cancelled):
        answered(Exchange(2, parent=Exchange(1, cancelled=True)), engine, meter)

    assert (engine.requests, meter.starts, meter.ends) == ([], [], [])


def test_a_live_request_passes_the_gate() -> None:
    """A request whose chain is live makes its call, and the meter sees it start and end."""
    engine = Engine(answers={"answer": "Paris"})
    meter = Meter()

    assert answered(Exchange(2, parent=Exchange(1)), engine, meter) == "Paris"
    assert (len(engine.requests), meter.starts) == (1, meter.ends)
