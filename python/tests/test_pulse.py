"""The pulse: an alive line each interval while anything of Ruby's is open in Python, and none while it is idle."""

import threading
import time
from typing import Final

import pytest

from dspy_rb.server import facts, pulse
from dspy_rb.server.pulse import Pulse
from dspy_rb.server.serve import Server
from dspy_rb.server.traffic import Exchange, Traffic
from dspy_rb.values import Hosting
from dspy_rb.wire.shapes import PROTOCOL, Completed, Hello, JsonValue
from tests.conftest import Start
from tests.support import WAIT, Engine, Peer, lm, predictor, wait_until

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
    recorder = facts.Recorder(peer.channel, Exchange(7), pulse=beating)
    model = lm(Engine())

    try:
        recorder.on_lm_start("late", model, {})
        wait_until(lambda: peer.alive >= BEATS)
        recorder.on_lm_end("late", None)
        quiet = settled(peer)

        assert settled(peer) == quiet
    finally:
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
