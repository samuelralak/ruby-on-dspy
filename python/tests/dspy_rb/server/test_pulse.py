"""The pulse: an alive line each interval while anything of Ruby's is open in Python, and none while it is idle."""

import threading
import time
from dataclasses import dataclass, field
from typing import Final

import dspy
import pytest
from dspy.utils.callback import BaseCallback

from dspy_rb import serve
from dspy_rb.server import pulse
from dspy_rb.server.pulse import Pulse
from dspy_rb.server.serve import Server
from dspy_rb.server.traffic import Traffic
from dspy_rb.values import Hosting
from dspy_rb.wire.shapes import PROTOCOL, Completed, Hello, JsonValue, Progress, Stopped
from tests.support.bounds import WAIT, wait_until
from tests.support.engine import Engine, lm
from tests.support.peer import Peer, Start
from tests.support.programs import predictor
from tests.support.recording import recorder, replied, serving

INTERVAL: Final = 0.05

# Alive lines enough to show the pulse beats on, not once by chance.
BEATS: Final = 3

# Long enough for several intervals, so a line that is due has come.
QUIET: Final = 6 * INTERVAL


@pytest.fixture(autouse=True)
def quick(monkeypatch: pytest.MonkeyPatch) -> None:
    """Beat at a short interval, so a test waits only a little for its lines."""
    monkeypatch.setattr(pulse, "ALIVE_INTERVAL", INTERVAL)


def settled(peer: Peer) -> int:
    """Give the count of alive lines once a quiet stretch has passed, so one written as it began has arrived."""
    time.sleep(QUIET)

    return peer.alive


def test_it_beats_while_a_request_is_open_and_falls_silent_once_none_is(peer: Peer) -> None:
    """Each interval while a request is open, an alive line; once it has answered, none, though the pulse runs."""
    traffic = Traffic()
    beating = Pulse.started(peer.channel, traffic)

    try:
        assert settled(peer) == 0

        exchange = traffic.open(Hello(id=1, protocol=PROTOCOL))

        wait_until(lambda: peer.alive >= BEATS)
        traffic.finish(exchange)
        quiet = settled(peer)

        assert settled(peer) == quiet
    finally:
        beating.stop()


def test_it_beats_while_a_model_call_runs_though_its_request_has_answered(peer: Peer) -> None:
    """A call still running after its request's reply keeps the lines coming, for Ruby waits for its progress."""
    beating = Pulse.started(peer.channel, Traffic())
    gate = threading.Event()
    engine = Engine(gate=gate, raw="ok")
    recorded = recorder(peer, 7)

    recorded.pulse = beating

    def late() -> None:
        with serving(recorded):
            lm(engine)("Still running at the reply?")

    calling = threading.Thread(target=late, daemon=True)

    try:
        calling.start()
        wait_until(lambda: engine.requests)

        counts = replied(recorded)

        wait_until(lambda: peer.alive >= BEATS)
        gate.set()
        calling.join(WAIT)
        quiet = settled(peer)

        assert counts == (0, 1)
        assert settled(peer) == quiet
    finally:
        gate.set()
        beating.stop()


def test_it_writes_nothing_once_stopped_though_a_request_is_open(peer: Peer) -> None:
    """Stopped at the end of Ruby's input, it writes no more, whatever is still open."""
    traffic = Traffic()
    beating = Pulse.started(peer.channel, traffic)

    traffic.open(Hello(id=1, protocol=PROTOCOL))
    wait_until(lambda: peer.alive >= 1)
    beating.stop()
    quiet = settled(peer)

    assert settled(peer) == quiet


def test_a_server_beats_while_a_call_waits_on_its_model_then_replies(peer: Peer, running: Start) -> None:
    """A model call longer than many intervals keeps Ruby hearing from the server, and its reply still follows."""
    gate = threading.Event()
    hosting = Hosting(lms={"standin": lm(Engine(answers={"answer": "Paris"}, gate=gate))}, deadline=WAIT)
    call: dict[str, JsonValue] = {
        "id": 3,
        "kind": "call",
        "predictor": predictor(),
        "lm": {"host": "standin"},
        "adapter": {"kind": "chat", "options": {}},
        "inputs": {"question": "Capital of France?"},
    }

    running(Server(peer.channel, hosting=hosting))
    peer.send_json(call)
    wait_until(lambda: peer.alive >= BEATS)
    gate.set()

    assert isinstance(peer.reply(), Completed)


class Stop(BaseException):
    """A host's stop, a BaseException as a host's own is."""


class Stopping(BaseCallback):
    """An LM's own callback that stops every call as it starts."""

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Stop the call."""
        del call_id, instance, inputs
        reason = "the cap is reached"

        raise Stop(reason)


def test_a_call_a_stop_ends_as_it_starts_is_never_counted_and_lets_the_pulse_go(
    peer: Peer,
    running: Start,
) -> None:
    """A call an LM's own hook stops is never sent, so it counts nothing and the pulse falls silent at the reply."""
    model = lm(Engine(answers={"answer": "Paris"}), callbacks=[Stopping()])
    hosting = Hosting(lms={"standin": model}, stops=(Stop,), deadline=WAIT)
    call: dict[str, JsonValue] = {
        "id": 4,
        "kind": "call",
        "predictor": predictor(),
        "lm": {"host": "standin"},
        "adapter": {"kind": "chat", "options": {}},
        "inputs": {"question": "Capital of France?"},
    }

    running(Server(peer.channel, hosting=hosting))
    reply = peer.ask(call)
    quiet = settled(peer)

    assert isinstance(reply, Stopped)
    assert (reply.unrecorded, reply.running) == (0, 0)
    assert settled(peer) == quiet


@dataclass
class StopsFirst(BaseCallback):
    """An LM's own callback that stops only the first call it sees start, as a ledger stops one past its cap."""

    stopped: threading.Event = field(default_factory=threading.Event)

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Stop the first call."""
        del call_id, instance, inputs

        if not self.stopped.is_set():
            self.stopped.set()
            reason = "the cap is reached"

            raise Stop(reason)


def test_a_stop_on_an_evaluates_worker_thread_counts_its_stragglers_running_and_the_pulse_falls_silent(
    peer: Peer,
    running: Start,
) -> None:
    """The stopped call is never counted; each one sent is recorded or counted running and follows, then silence."""
    engine = Engine(answers={"answer": "Paris"})
    model = lm(engine, callbacks=[StopsFirst()])
    hosting = Hosting(lms={"standin": model}, stops=(Stop,), deadline=WAIT)
    rows: list[JsonValue] = [
        {"record": {"question": f"Q{each}?", "answer": "Paris"}, "input_keys": ["question"]} for each in range(2)
    ]
    evaluate: dict[str, JsonValue] = {
        "id": 5,
        "kind": "evaluate",
        "program": predictor(),
        "devset": rows,
        "metric": {"name": "answer_exact_match"},
        "lm": {"host": "standin"},
        "adapter": {"kind": "chat", "options": {}},
        "options": {"num_threads": 2},
        "overrides": {},
    }

    running(Server(peer.channel, threads=4, hosting=hosting))
    reply = peer.ask(evaluate)

    assert isinstance(reply, Stopped)

    late = [peer.line() for _ in range(reply.running)]
    quiet = settled(peer)

    assert (reply.unrecorded, len(peer.calls(5)) + reply.running) == (0, len(engine.requests))
    assert all(isinstance(each, Progress) for each in late)
    assert settled(peer) == quiet


def test_a_hosts_serve_stops_its_pulse_as_it_returns(peer: Peer) -> None:
    """Each serve of a host ends its pulse with it, so no host keeps a thread for every serve it has run."""
    before = pulses()
    hosting = Hosting(lms={"standin": lm(Engine())}, deadline=WAIT)
    serving = threading.Thread(target=serve, args=(peer.channel, hosting), daemon=True)

    serving.start()
    wait_until(lambda: pulses() > before)
    peer.end()
    serving.join(WAIT)
    wait_until(lambda: pulses() == before)

    assert not serving.is_alive()


def pulses() -> int:
    """Count the pulse threads alive."""
    return sum(thread.name == "dspy_rb-pulse" for thread in threading.enumerate())
