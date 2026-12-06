"""Ruby's callbacks: Python's own ids, answers, exceptions, nested requests on the waiting thread, cancel, the end."""

import copy
import json
import queue
import threading
import time
from dataclasses import dataclass, field

import dspy
import pytest
from dspy.lm15 import RateLimitError

from dspy_rb.server import ruby as ruby_module
from dspy_rb.server import traffic
from dspy_rb.server.ruby import (
    Inbound,
    _Waiter,  # pyright: ignore[reportPrivateUsage] - the one place a delivery meets a waiter's end.
)
from dspy_rb.server.serve import Server
from dspy_rb.server.traffic import Exchange
from dspy_rb.wire.shapes import (
    CallRequest,
    Completed,
    Failed,
    Generated,
    JsonValue,
    Pooled,
    Predictor,
    Raised,
    Refused,
    Returned,
    RubyFailure,
    ToolCall,
    Welcome,
)
from dspy_rb.wire.shapes import Cancelled as CancelledReply
from tests.support.bounds import WAIT, wait_until
from tests.support.engine import Engine, Lms, lm, text
from tests.support.peer import Peer, Start, shut
from tests.support.programs import ASKS, QA, asking, predictor

HELLO: dict[str, JsonValue] = {"id": 99, "kind": "hello", "protocol": 2}

# Ids at or past this one are the nested requests a test makes.
NESTED = 100


def call(request_id: int, question: str = "Who wrote Hamlet?", **changes: JsonValue) -> dict[str, JsonValue]:
    """Make a call on the stand-in LM, its predictor the program that asks Ruby unless `changes` say otherwise."""
    return {
        "id": request_id,
        "kind": "call",
        "predictor": predictor(instructions=ASKS),
        "lm": {"model": "standin", "options": {}},
        "adapter": {"kind": "chat", "options": {}},
        "inputs": {"question": question},
        **changes,
    }


def nested(request_id: int, callback: int, **changes: JsonValue) -> dict[str, JsonValue]:
    """Make a plain predictor call that a Ruby callback makes while it is served."""
    return call(request_id, "the inner question", predictor=predictor(), within=callback, **changes)


def test_a_callback_carries_pythons_own_id_and_the_request_it_serves_and_takes_rubys_value(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    engine = Engine(answers={"answer": "Paris"})

    lms(standin=lm(engine))
    server = Server(peer.channel)

    asking(monkeypatch, server)
    running(server)
    peer.send_json(call(5, "capital?"))

    assert peer.reply() == ToolCall(id=1, request=5, tool="lookup", args={"question": "capital?"})

    peer.send_json({"id": 1, "kind": "returned", "value": "the capital of France"})
    reply = peer.reply()

    assert isinstance(reply, Completed)
    assert reply.outputs == {"answer": "Paris"}
    assert "the capital of France" in text(engine.requests[0])


def test_each_callback_is_answered_by_its_own_id_in_any_order(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    engine = Engine()

    lms(standin=lm(engine))
    server = Server(peer.channel, threads=2)

    asking(monkeypatch, server)
    running(server)
    peer.send_json(call(1, "one"))
    peer.send_json(call(2, "two"))
    asked = [peer.reply(), peer.reply()]

    assert all(isinstance(each, ToolCall) for each in asked)

    by_request = {each.request: each.id for each in asked if isinstance(each, ToolCall)}

    assert sorted(by_request.values()) == [1, 2]

    for request in (2, 1):
        peer.send_json({"id": by_request[request], "kind": "returned", "value": f"for {request}"})

    replies = [peer.reply(), peer.reply()]

    assert sorted(each.id for each in replies if isinstance(each, Completed)) == [1, 2]
    assert sorted("for 1" in text(each) for each in engine.requests) == [False, True]


@pytest.mark.parametrize("ancestry", [["RubyError", "Exception", "BaseException"], ["RubyAbort", "BaseException"]])
def test_a_ruby_exception_fails_the_request_as_dspy_would_or_escapes_it_when_fatal(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
    ancestry: list[str],
) -> None:
    lms(standin=lm(Engine()))
    server = Server(peer.channel)

    asking(monkeypatch, server)
    running(server)
    peer.send_json(call(1))
    peer.reply()
    fatal = ancestry[0] == "RubyAbort"
    error: dict[str, JsonValue] = {"ruby_class": "ArgumentError", "message": "no such city", "fatal": fatal}

    peer.send_json({"id": 1, "kind": "raised", "error": error})
    reply = peer.reply()

    assert isinstance(reply, Failed)
    assert (reply.error.ancestry, reply.error.message) == (ancestry, "ArgumentError: no such city")
    assert isinstance(peer.ask(HELLO), Welcome)


def test_a_nested_request_is_served_on_the_thread_waiting_for_its_callback_before_the_answer(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    engine = Engine(answers={"answer": "Shakespeare"})

    lms(standin=lm(engine))
    server = Server(peer.channel)
    program = asking(monkeypatch, server)

    running(server)
    peer.send_json(call(1))
    peer.reply()
    peer.send_json(nested(2, 1))
    inner = peer.reply()

    assert isinstance(inner, Completed)
    assert inner.outputs == {"answer": "Shakespeare"}

    peer.send_json({"id": 1, "kind": "returned", "value": "ok"})

    assert isinstance(peer.reply(), Completed)
    assert engine.threads == [program.threads[0], program.threads[0]]


def test_a_nested_direct_call_is_served_on_the_thread_waiting_for_its_callback_too(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    engine = Engine(answers={"answer": "Paris"})

    lms(standin=lm(engine))
    server = Server(peer.channel)
    program = asking(monkeypatch, server)
    generate: dict[str, JsonValue] = {
        "id": 2,
        "kind": "generate",
        "lm": {"model": "standin", "options": {}},
        "prompt": "the inner question",
        "options": {},
        "within": 1,
    }

    running(server)
    peer.send_json(call(1))
    peer.reply()
    peer.send_json(generate)
    inner = peer.reply()

    assert isinstance(inner, Generated)
    assert (inner.id, len(inner.outputs)) == (2, 1)

    peer.send_json({"id": 1, "kind": "returned", "value": "ok"})

    assert isinstance(peer.reply(), Completed)
    assert engine.threads == [program.threads[0], program.threads[0]]


def test_a_ruby_exception_naming_a_nested_requests_own_is_raised_as_that_very_exception(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    failing = Engine(error=RateLimitError("slow down", provider="standin"))

    lms(standin=lm(Engine()), failing=lm(failing))
    server = Server(peer.channel)

    asking(monkeypatch, server)
    running(server)
    peer.send_json(call(1))
    peer.reply()
    peer.send_json(nested(2, 1, lm={"model": "failing", "options": {}}))

    assert isinstance(peer.reply(), Failed)

    error: dict[str, JsonValue] = {
        "ruby_class": "DSPyRb::LMRateLimitError",
        "message": "slow down",
        "fatal": False,
        "of": 2,
    }

    peer.send_json({"id": 1, "kind": "raised", "error": error})
    reply = peer.reply()

    assert isinstance(reply, Failed)
    assert reply.error.ancestry[0] == "LMRateLimitError"


def test_a_nested_request_for_no_waiting_callback_is_refused(peer: Peer, lms: Lms, running: Start) -> None:
    lms(standin=lm(Engine()))
    running(Server(peer.channel))

    reply = peer.ask(nested(3, 9))

    assert reply == Refused(id=3, reason="no callback 9 is waiting")


def test_a_cancel_wakes_the_waiting_thread_at_once_and_nothing_more_runs(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    engine = Engine()

    lms(standin=lm(engine))
    server = Server(peer.channel)

    asking(monkeypatch, server)
    running(server)
    peer.send_json(call(1))
    peer.reply()
    peer.send_json({"kind": "cancel", "of": 1})

    assert peer.reply_within(2) == CancelledReply(id=1)
    assert engine.requests == []
    assert isinstance(peer.ask(HELLO), Welcome)


def test_a_cancel_during_a_nested_call_stops_its_next_model_call_at_the_gate(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    gate = threading.Event()
    slow = Engine(gate=gate, raw="no fields at all")

    lms(standin=lm(Engine()), slow=lm(slow))
    server = Server(peer.channel)

    asking(monkeypatch, server)
    running(server)
    peer.send_json(call(1))
    peer.reply()
    peer.send_json(nested(2, 1, lm={"model": "slow", "options": {}}))

    wait_until(lambda: slow.requests)

    peer.send_json({"kind": "cancel", "of": 1})

    # Lines are taken in order, so once hello is answered the cancel has been taken.
    assert isinstance(peer.ask(HELLO), Welcome)

    gate.set()

    assert [peer.reply(), peer.reply()] == [CancelledReply(id=2), CancelledReply(id=1)]
    assert len(slow.requests) == 1


def test_a_request_that_has_answered_writes_no_callback(peer: Peer) -> None:
    server = Server(peer.channel)
    outcomes: list[object] = []

    def ask() -> None:
        with dspy.context(**{traffic.KEY: Exchange(9, finished=True)}):
            outcomes.append(
                server.ruby.ask(lambda callback, request: ToolCall(id=callback, request=request, tool="t", args={})),
            )

    asking = threading.Thread(target=ask, daemon=True)

    asking.start()
    asking.join(WAIT)

    assert [type(each) for each in outcomes] == [traffic.Halted]
    assert peer.reply_within(0.3) is None
    peer.channel.close()


def test_the_end_of_input_wakes_the_waiting_thread_writes_nothing_and_serving_returns(
    peer: Peer,
    lms: Lms,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    lms(standin=lm(Engine()))
    server = Server(peer.channel)

    asking(monkeypatch, server)

    # Read until the end of input, wait for the calls in flight, then close.
    def serving() -> None:
        server.run()
        server.drain()
        peer.channel.close()

    thread = threading.Thread(target=serving, daemon=True)

    thread.start()

    try:
        peer.send_json(call(1))

        assert isinstance(peer.reply(), ToolCall)

        peer.end()
        thread.join(WAIT)

        assert not thread.is_alive()
        assert peer.rest() == []
    finally:
        shut(server)


def test_an_answer_ruby_could_not_write_whole_ends_its_wait_as_fatal(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    lms(standin=lm(Engine()))
    server = Server(peer.channel)

    asking(monkeypatch, server)
    running(server)
    peer.send_json(call(1))
    peer.reply()
    peer.send_json({"id": 1, "kind": "returned", "value": 1, "note": "a secret"})
    reply = peer.reply()

    assert isinstance(reply, Failed)
    assert reply.error.ancestry[0] == "RubyAbort"
    assert "secret" not in reply.error.message


def test_a_nested_request_arriving_as_its_wait_ends_is_refused_never_left_unanswered(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    lms(standin=lm(Engine()))
    server = Server(peer.channel)

    asking(monkeypatch, server)
    running(server)
    peer.send_json(call(1))
    peer.reply()
    peer.send(json.dumps({"kind": "cancel", "of": 1}) + "\n" + json.dumps(nested(2, 1)))
    replies = {each.id: each for each in (peer.reply(), peer.reply())}

    assert replies[1] == CancelledReply(id=1)
    assert isinstance(replies[2], Refused)
    assert "is waiting" in replies[2].reason or "no longer waiting" in replies[2].reason


def test_callbacks_that_hold_every_pool_thread_still_finish_their_nested_requests(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    lms(standin=lm(Engine()))
    server = Server(peer.channel, threads=2)
    asked_by: dict[int, int] = {}
    finished: list[int] = []

    asking(monkeypatch, server)
    running(server)

    for request in range(1, 5):
        peer.send_json(call(request, f"question {request}"))

    # As Ruby does: a callback is answered only once its nested request has replied.
    while len(finished) < len(range(1, 5)):
        match peer.reply():
            case ToolCall(id=callback):
                asked_by[NESTED + callback] = callback
                peer.send_json(nested(NESTED + callback, callback))
            case Completed(id=request) if request >= NESTED:
                peer.send_json({"id": asked_by[request], "kind": "returned", "value": "ok"})
            case Completed(id=request):
                finished.append(request)
            case _:
                pass

    assert sorted(finished) == [1, 2, 3, 4]


def test_a_cancel_read_before_its_call_starts_stops_it_before_any_model_call(
    peer: Peer,
    lms: Lms,
    running: Start,
) -> None:
    gate = threading.Event()
    engine = Engine(gate=gate)
    plain = predictor()

    lms(standin=lm(engine))
    running(Server(peer.channel, threads=1))
    peer.send_json(call(1, predictor=plain))
    wait_until(lambda: engine.requests)
    peer.send(json.dumps(call(2, predictor=plain)) + "\n" + json.dumps({"kind": "cancel", "of": 2}))

    # Lines are taken in order, so once hello is answered the cancel has been taken.
    assert isinstance(peer.ask(HELLO), Welcome)

    gate.set()
    replies = {each.id: type(each) for each in (peer.reply(), peer.reply())}

    assert replies == {1: Completed, 2: CancelledReply}
    assert len(engine.requests) == 1


def test_a_cancel_read_for_a_nested_request_waiting_its_turn_stops_it_before_any_model_call(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    gate = threading.Event()
    slow = Engine(gate=gate)
    plain = Engine()

    lms(standin=lm(Engine()), slow=lm(slow), plain=lm(plain))
    server = Server(peer.channel)

    asking(monkeypatch, server)
    running(server)
    peer.send_json(call(1))
    peer.reply()
    peer.send_json(nested(2, 1, lm={"model": "slow", "options": {}}))
    wait_until(lambda: slow.requests)
    peer.send(
        json.dumps(nested(3, 1, lm={"model": "plain", "options": {}})) + "\n" + json.dumps({"kind": "cancel", "of": 3}),
    )

    assert isinstance(peer.ask(HELLO), Welcome)

    gate.set()

    assert [type(peer.reply()), peer.reply()] == [Completed, CancelledReply(id=3)]
    assert plain.requests == []


def test_a_nested_request_delivered_as_its_wait_ends_is_refused_never_lost(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    class Slow(queue.SimpleQueue[Inbound]):
        """An inbox whose waiter takes Ruby's answer slowly, and whose next delivery is slower still."""

        def get(self, block: bool = True, timeout: float | None = None) -> Inbound:  # noqa: FBT001, FBT002 - SimpleQueue's own signature.
            """Take the next item, pausing after Ruby's answer, as a waiter preempted there would."""
            item = super().get(block, timeout)

            if isinstance(item, Returned):
                time.sleep(0.2)

            return item

        def put(self, item: Inbound, block: bool = True, timeout: float | None = None) -> None:  # noqa: FBT001, FBT002 - SimpleQueue's own signature.
            """Give the item, pausing first unless it is Ruby's answer, as a reader preempted there would."""
            if not isinstance(item, Returned):
                time.sleep(0.4)

            super().put(item, block, timeout)

    @dataclass
    class Waiter(_Waiter):
        """A waiter on the slow inbox."""

        inbox: queue.SimpleQueue[Inbound] = field(default_factory=Slow)

    lms(standin=lm(Engine()))
    server = Server(peer.channel)

    asking(monkeypatch, server)
    monkeypatch.setattr(ruby_module, "_Waiter", Waiter)
    running(server)
    peer.send_json(call(1))
    peer.reply()
    peer.send(json.dumps({"id": 1, "kind": "returned", "value": "ok"}) + "\n" + json.dumps(nested(2, 1)))
    replies = {each.id: each for each in (peer.reply(), peer.reply())}

    assert isinstance(replies[1], Completed)
    assert replies[2] == Refused(id=2, reason="callback 1 is no longer waiting")


def test_a_request_cancelled_as_its_callback_is_asked_writes_none(peer: Peer) -> None:
    @dataclass(eq=False)
    class Cancelling(Exchange):
        """An exchange cancelled just after its first look, as a cancel read then, with no waiter yet to wake, is."""

        looks: int = 0

        def stopped(self) -> bool:
            """Answer as the exchange stood at each look."""
            self.looks += 1

            return self.looks > 1

    server = Server(peer.channel)
    outcomes: list[object] = []

    def ask() -> None:
        with dspy.context(**{traffic.KEY: Cancelling(9)}):
            outcomes.append(
                server.ruby.ask(lambda callback, request: ToolCall(id=callback, request=request, tool="t", args={})),
            )

    asking = threading.Thread(target=ask, daemon=True)

    asking.start()
    asking.join(WAIT)

    assert [type(each) for each in outcomes] == [traffic.Halted]
    assert peer.reply_within(0.3) is None
    peer.channel.close()


def test_a_nested_call_is_written_once_under_its_own_request_and_joins_the_outer_trace(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    lms(standin=lm(Engine(answers={"answer": "Shakespeare"})))
    server = Server(peer.channel)
    program = asking(monkeypatch, server)

    running(server)
    peer.send_json(call(1))
    peer.reply()

    assert isinstance(peer.ask(nested(2, 1)), Completed)

    peer.send_json({"id": 1, "kind": "returned", "value": "ok"})

    assert isinstance(peer.reply(), Completed)
    assert [len(peer.calls(1)), len(peer.calls(2))] == [1, 1]
    assert [inputs for _, inputs, _ in program.traces[0]] == [{"question": "the inner question"}]


def test_an_answer_for_a_request_that_has_answered_is_cancelled_not_raised_into_dspy(peer: Peer) -> None:
    server = Server(peer.channel)
    exchange = Exchange(9)
    outcomes: list[object] = []

    def ask() -> None:
        with dspy.context(**{traffic.KEY: exchange}):
            outcomes.append(
                server.ruby.ask(lambda callback, request: ToolCall(id=callback, request=request, tool="t", args={})),
            )

    asking = threading.Thread(target=ask, daemon=True)

    asking.start()

    assert isinstance(peer.reply(), ToolCall)

    # Its request answered on another thread, as an evaluate's does while copies still run: nothing wakes this one.
    exchange.finished = True
    server.ruby.deliver(1, Raised(id=1, error=RubyFailure(ruby_class="ArgumentError", message="m", fatal=False)))
    asking.join(WAIT)

    assert [type(each) for each in outcomes] == [traffic.Halted]
    peer.channel.close()


def test_a_deep_copy_of_the_ruby_side_is_itself(ruby: ruby_module.Ruby) -> None:
    assert copy.deepcopy({"ruby": ruby})["ruby"] is ruby


def test_a_request_nested_in_a_callback_asked_with_no_program_has_none_though_its_parents_has_one(peer: Peer) -> None:
    opened: list[dspy.Module | None] = []

    def serve(request: Pooled, exchange: Exchange) -> None:
        del request
        opened.append(exchange.program)

    ruby = ruby_module.Ruby(peer.channel, traffic.Traffic(), serve=serve)

    def ask() -> None:
        with dspy.context(**{traffic.KEY: Exchange(7, program=dspy.Module())}):
            ruby.ask(lambda callback, request: ToolCall(id=callback, request=request, tool="t", args={}))

    asking = threading.Thread(target=ask, daemon=True)

    asking.start()
    callback = peer.reply()

    assert isinstance(callback, ToolCall)

    ruby.nest(callback.id, CallRequest(id=8, predictor=Predictor(kind="predict", fields=QA), inputs={}))
    ruby.deliver(callback.id, Returned(id=callback.id, value=None))
    asking.join(WAIT)

    assert opened == [None]


def test_a_callback_asked_in_a_nested_request_keeps_its_calls_inputs_with_its_askers_for_its_answer(peer: Peer) -> None:
    held: dict[int, dict[str, object]] = {}
    given: list[object] = []

    def serve(request: Pooled, exchange: Exchange) -> None:
        exchange.inputs = {"steps": [request.id]}
        given.append(exchange.held)

    ruby = ruby_module.Ruby(peer.channel, traffic.Traffic(), serve=serve)

    def ask() -> None:
        with dspy.context(**{traffic.KEY: Exchange(7, held=held)}):
            ruby.ask(lambda callback, request: ToolCall(id=callback, request=request, tool="t", args={}))

    asking = threading.Thread(target=ask, daemon=True)

    asking.start()
    callback = peer.reply()

    assert isinstance(callback, ToolCall)

    ruby.nest(callback.id, CallRequest(id=8, predictor=Predictor(kind="predict", fields=QA), inputs={}))
    ruby.deliver(callback.id, Returned(id=callback.id, value=None))
    asking.join(WAIT)

    assert held == {8: {"steps": [8]}}
    assert given[0] is held
