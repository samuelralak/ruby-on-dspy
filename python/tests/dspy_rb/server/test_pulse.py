"""The pulse: an alive line each interval while anything of Ruby's is open in Python, and none while it is idle."""

import threading
import time
from typing import Final

import pytest

from dspy_rb.server import pulse
from dspy_rb.server.pulse import Pulse
from dspy_rb.server.serve import Server
from dspy_rb.server.traffic import Traffic
from dspy_rb.wire.shapes import PROTOCOL, Completed, Hello, JsonValue
from tests.support.bounds import WAIT, wait_until
from tests.support.engine import Engine, Lms, lm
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
    traffic = Traffic()
    beating = Pulse.started(peer.channel, traffic)

    traffic.open(Hello(id=1, protocol=PROTOCOL))
    wait_until(lambda: peer.alive >= 1)
    beating.stop()
    quiet = settled(peer)

    assert settled(peer) == quiet


def test_a_server_beats_while_a_call_waits_on_its_model_then_replies(peer: Peer, lms: Lms, running: Start) -> None:
    gate = threading.Event()
    call: dict[str, JsonValue] = {
        "id": 3,
        "kind": "call",
        "predictor": predictor(),
        "lm": {"model": "standin", "options": {}},
        "adapter": {"kind": "chat", "options": {}},
        "inputs": {"question": "Capital of France?"},
    }

    lms(standin=lm(Engine(answers={"answer": "Paris"}, gate=gate)))
    running(Server(peer.channel))
    peer.send_json(call)
    wait_until(lambda: peer.alive >= BEATS)
    gate.set()

    assert isinstance(peer.reply(), Completed)
