"""The pulse: an alive line each interval while anything of Ruby's is open in Python, and none while it is idle."""

import contextlib
import threading
import time
from dataclasses import dataclass, field
from typing import Final

import dspy
import pytest
from dspy.utils.callback import ACTIVE_CALL_ID, BaseCallback

from dspy_rb import serve
from dspy_rb.server import facts, pulse
from dspy_rb.server.pulse import Pulse
from dspy_rb.server.serve import Server
from dspy_rb.server.traffic import Exchange, Traffic
from dspy_rb.values import Hosting
from dspy_rb.wire.shapes import PROTOCOL, Completed, Hello, JsonValue, Progress, Stopped
from tests.conftest import Start
from tests.support.bounds import WAIT, wait_until
from tests.support.engine import Engine, lm
from tests.support.guarding_host import Guarding, Screening
from tests.support.peer import Peer
from tests.support.programs import predictor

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


class Stop(BaseException):
    """A host's stop, a BaseException as a host's own is."""


class Stopping(BaseCallback):
    """An LM's own callback that stops every call as it starts, leaving the recorder's start open."""

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Stop the call."""
        del call_id, instance, inputs
        reason = "the cap is reached"

        raise Stop(reason)


def test_a_call_a_stop_leaves_open_on_its_requests_thread_is_unrecorded_and_lets_the_pulse_go(
    peer: Peer,
    running: Start,
) -> None:
    """DSPy runs a call on its caller's thread, so a start the stop left open there is over once the reply is out."""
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
    assert (reply.unrecorded, reply.running) == (1, 0)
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


def test_a_stop_on_an_evaluates_worker_thread_is_unrecorded_at_the_reply_and_the_pulse_falls_silent(
    peer: Peer,
    running: Start,
) -> None:
    """The module DSPy ends as the stop leaves it lets the stopped call go there, before the evaluate's reply."""
    model = lm(Engine(answers={"answer": "Paris"}), callbacks=[StopsFirst()])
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

    assert reply.unrecorded == 1
    assert all(isinstance(each, Progress) for each in late)
    assert settled(peer) == quiet


def straggling(
    recorder: facts.Recorder,
    *starts: str,
    ends: threading.Event,
    within: str | None = None,
) -> threading.Thread:
    """Start each call on a thread of its own, within the call given, the thread living on until `ends` is set."""
    started = threading.Event()

    def straggle() -> None:
        ACTIVE_CALL_ID.set(within)

        for each in starts:
            recorder.on_lm_start(each, lm(Engine()), {})

        started.set()
        ends.wait(WAIT)

    thread = threading.Thread(target=straggle, daemon=True)

    thread.start()
    started.wait(WAIT)

    return thread


def test_a_call_open_on_another_thread_at_the_reply_runs_on_and_keeps_the_pulse(peer: Peer) -> None:
    """A call another thread started, as an evaluate's straggler, is still running at the reply, and the pulse beats."""
    beating = Pulse.started(peer.channel, Traffic())
    recorder = facts.Recorder(peer.channel, Exchange(8), pulse=beating)
    ends = threading.Event()

    try:
        straggling(recorder, "straggler", ends=ends)

        with recorder.settled() as counts:
            pass

        beats = peer.alive

        wait_until(lambda: peer.alive >= beats + BEATS)

        assert counts == (0, 1)
    finally:
        ends.set()
        beating.stop()


def test_a_call_whose_thread_has_ended_is_unrecorded_at_the_reply_and_lets_the_pulse_go(peer: Peer) -> None:
    """No call outlives its thread, so a start an ended thread left open is over at the reply."""
    beating = Pulse.started(peer.channel, Traffic())
    recorder = facts.Recorder(peer.channel, Exchange(9), pulse=beating)
    ends = threading.Event()

    try:
        ends.set()
        straggling(recorder, "gone", ends=ends).join(WAIT)

        with recorder.settled() as counts:
            pass

        quiet = settled(peer)

        assert counts == (1, 0)
        assert settled(peer) == quiet
    finally:
        beating.stop()


def test_a_call_whose_thread_ends_after_the_reply_is_let_go_at_the_next_beat(peer: Peer) -> None:
    """A thread that ends after the reply ends its open call with it, so the pulse falls silent at its next beat."""
    beating = Pulse.started(peer.channel, Traffic())
    recorder = facts.Recorder(peer.channel, Exchange(10), pulse=beating)
    ends = threading.Event()

    try:
        thread = straggling(recorder, "late", ends=ends)

        with recorder.settled() as counts:
            pass

        ends.set()
        thread.join(WAIT)
        quiet = settled(peer)

        assert counts == (0, 1)
        assert settled(peer) == quiet
    finally:
        beating.stop()


def test_a_threads_later_call_leaves_its_earlier_open_one_running_and_its_end_is_recorded(peer: Peer) -> None:
    """A thread can have two calls open, as a host's hook that calls a model as a call starts does: both run on."""
    recorder = facts.Recorder(peer.channel, Exchange(11))
    ends = threading.Event()

    try:
        straggling(recorder, "first", "second", ends=ends)

        with recorder.settled() as counts:
            pass

        recorder.on_lm_end("first", None)

        with recorder.settled() as after:
            pass

        assert (counts, after) == ((0, 2), (0, 1))
        assert isinstance(peer.line(), Progress)
    finally:
        ends.set()


def test_a_call_let_go_is_counted_once_though_an_end_comes_for_it(peer: Peer) -> None:
    """A call let go is counted unrecorded, so an end for it after counts nothing more and writes nothing."""
    recorder = facts.Recorder(peer.channel, Exchange(12))
    ends = threading.Event()

    ends.set()
    straggling(recorder, "gone", ends=ends).join(WAIT)

    with recorder.settled() as counts:
        pass

    recorder.on_lm_end("gone", None)

    with recorder.settled() as after:
        pass

    assert (counts, after) == ((1, 0), (1, 0))

    with pytest.raises(TimeoutError):
        peer.line(QUIET)


def asked(recorder: facts.Recorder, model: dspy.LM) -> dspy.Prediction:
    """Ask a Predict one question on `model`, as `recorder`'s request."""
    with dspy.context(lm=model, adapter=dspy.ChatAdapter(), callbacks=[recorder]):
        return dspy.Predict("question -> answer")(question="Capital of France?")


def test_a_call_a_stop_leaves_open_in_a_module_is_let_go_as_the_module_ends_while_its_thread_lives(peer: Peer) -> None:
    """DSPy ends a module whatever it raised, so a start a stop left open inside it is over once the module is."""
    recorder = facts.Recorder(peer.channel, Exchange(13))
    model = lm(Engine(), callbacks=[Stopping()])
    ended = threading.Event()
    ends = threading.Event()

    def stopped_inside_a_module() -> None:
        with contextlib.suppress(Stop):
            asked(recorder, model)

        ended.set()
        ends.wait(WAIT)

    thread = threading.Thread(target=stopped_inside_a_module, daemon=True)

    try:
        thread.start()
        ended.wait(WAIT)

        with recorder.settled() as counts:
            pass

        assert (counts, thread.is_alive()) == ((1, 0), True)
    finally:
        ends.set()


def test_a_call_a_module_runs_on_another_thread_runs_on_past_the_modules_end(peer: Peer) -> None:
    """ParallelExecutor gives its workers the module's id (utils/parallelizer.py:72), and their calls may outlive it."""
    recorder = facts.Recorder(peer.channel, Exchange(14))
    ends = threading.Event()

    try:
        straggling(recorder, "worker", ends=ends, within="module")
        recorder.on_module_end("module", None)

        with recorder.settled() as counts:
            pass

        assert counts == (0, 1)
    finally:
        ends.set()


def test_a_call_a_hosts_start_hook_makes_inside_another_leaves_that_one_to_run_and_both_are_recorded(
    peer: Peer,
) -> None:
    """DSPy makes a call active only after its start hooks, so a call one makes runs first, and both are recorded."""
    recorder = facts.Recorder(peer.channel, Exchange(15))
    guard = Engine(raw="allowed")
    model = lm(Engine(answers={"answer": "Paris"}), callbacks=[Guarding(lm(guard))])
    prediction = asked(recorder, model)

    with recorder.settled() as counts:
        pass

    made = [peer.line(), peer.line()]

    assert (prediction.answer, counts, len(guard.requests)) == ("Paris", (0, 0), 1)
    assert [each.call.messages[0].role for each in made if isinstance(each, Progress)] == ["user", "system"]


def test_a_module_a_hosts_start_hook_runs_inside_a_call_leaves_that_call_to_run_and_be_recorded(peer: Peer) -> None:
    """A module ends only its own calls, so one a hook runs before a call is made leaves that call to run."""
    recorder = facts.Recorder(peer.channel, Exchange(16))
    prediction = asked(recorder, lm(Engine(answers={"answer": "Paris"}), callbacks=[Screening()]))

    with recorder.settled() as counts:
        pass

    assert (prediction.answer, counts) == ("Paris", (0, 0))
    assert isinstance(peer.line(), Progress)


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
