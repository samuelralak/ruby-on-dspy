"""The server: every request kind, every outcome, concurrency, and DSPy's history."""

import json
import threading
from concurrent.futures import ThreadPoolExecutor
from typing import Final, cast

import dspy
import pytest
from dspy.clients import base_lm
from dspy.lm15 import RateLimitError
from dspy.utils import dummies
from dspy.utils.callback import BaseCallback

from dspy_rb.__main__ import keep_history
from dspy_rb.server import build, conversion, facts, state, traffic
from dspy_rb.server.ruby import Ruby
from dspy_rb.server.serve import Server
from dspy_rb.wire.shapes import (
    LM,
    PACKAGE,
    PROTOCOL,
    Cancelled,
    Compiled,
    Completed,
    Described,
    DummyLM,
    Example,
    Failed,
    GateCall,
    Generated,
    JsonValue,
    Loaded,
    NextCall,
    Permuted,
    ProgramCall,
    ProgramState,
    Refused,
    RubyProgram,
    Unfit,
    Usage,
    Welcome,
)
from tests.support.bounds import WAIT, wait_until
from tests.support.engine import Engine, Lms, lm
from tests.support.peer import Peer, Start, shut
from tests.support.programs import part, predictor


def call(request_id: int, **changes: JsonValue) -> dict[str, JsonValue]:
    """Make a call request on the stand-in LM with the chat adapter."""
    return {
        "id": request_id,
        "kind": "call",
        "program": predictor(),
        "component": "answer",
        "lm": {"model": "standin", "options": {}},
        "adapter": {"kind": "chat", "options": {}},
        "inputs": {"question": "Who wrote Hamlet?"},
        **changes,
    }


def generate(request_id: int, **options: JsonValue) -> dict[str, JsonValue]:
    """Make a direct call of the stand-in LM, with DSPy's options for it."""
    return {
        "id": request_id,
        "kind": "generate",
        "lm": {"model": "standin", "options": {}},
        "prompt": "What is the capital of France?",
        "options": options,
    }


def compile_request(request_id: int) -> dict[str, JsonValue]:
    """Ask LabeledFewShot for one demo on a lone predictor, on the stand-in LM."""
    return {
        "id": request_id,
        "kind": "compile",
        "optimizer": {"name": "labeled_few_shot", "k": 1},
        "student": predictor(),
        "trainset": [{"record": {"question": "?", "answer": "!"}, "input_keys": ["question"]}],
        "lm": {"model": "standin", "options": {}},
    }


def test_hello_welcomes_with_versions(peer: Peer, running: Start) -> None:
    running(Server(peer.channel))

    reply = peer.ask({"id": 1, "kind": "hello", "protocol": 1})

    assert isinstance(reply, Welcome)
    assert (reply.id, reply.protocol, reply.package, reply.dspy) == (1, PROTOCOL, PACKAGE, "3.5.0")
    assert reply.python.startswith("3.12.")


def test_describe_is_answered_while_every_pool_thread_is_busy(peer: Peer, lms: Lms, running: Start) -> None:
    gate = threading.Event()
    engine = Engine(gate=gate)

    lms(standin=lm(engine))
    running(Server(peer.channel, threads=1))
    peer.send_json(call(1))

    wait_until(lambda: engine.requests)

    peer.send_json({"id": 2, "kind": "describe", "predictor": predictor()})

    try:
        described = peer.reply_within(2)
    finally:
        gate.set()

    assert isinstance(described, Described)
    assert isinstance(peer.reply(), Completed)


def test_a_permute_is_answered_while_every_pool_thread_is_busy_and_a_load_runs_on_the_pool(
    peer: Peer,
    lms: Lms,
    running: Start,
) -> None:
    gate = threading.Event()
    engine = Engine(gate=gate)

    lms(standin=lm(engine))
    running(Server(peer.channel, threads=1))
    peer.send_json(call(1))

    wait_until(lambda: engine.requests)

    peer.send_json({"id": 2, "kind": "load", "source": {"name": "colors", "train_size": 2}})
    peer.send_json({"id": 3, "kind": "permute", "draw": "shuffle", "count": 3, "seed": 0})

    try:
        permuted = peer.reply_within(2)
    finally:
        gate.set()

    assert permuted == Permuted(id=3, parts=[[0, 2, 1]])
    assert isinstance(peer.reply(), Completed)

    loaded = peer.reply()

    assert isinstance(loaded, Loaded)
    assert [(split.name, len(split.examples or [])) for split in loaded.splits or []][:2] == [("train", 2), ("dev", 55)]


def test_a_call_completes_with_its_outputs_and_each_model_calls_facts(peer: Peer, lms: Lms, running: Start) -> None:
    lms(standin=lm(Engine(answers={"answer": "Shakespeare"}, cost=0.0025)))
    running(Server(peer.channel))

    reply = peer.ask(call(3))

    assert isinstance(reply, Completed)
    assert (reply.outputs, reply.unrecorded, reply.running) == ({"answer": "Shakespeare"}, 0, 0)
    [made] = peer.calls(3)

    assert (made.component, made.model, made.response_model) == ("answer", "standin/model", "standin-1")
    assert made.instruction == "Given the fields `question`, produce the fields `answer`."
    assert [message.role for message in made.messages] == ["system", "user", "assistant"]
    assert "Shakespeare" in made.messages[-1].text
    assert made.usage is not None
    assert (made.usage.prompt_tokens, made.usage.completion_tokens, made.usage.cached_tokens) == (40, 8, 3)
    assert (made.settings.temperature, made.settings.max_tokens) == (1.0, 1000)
    assert (made.outcome, made.cache_hit, made.error, made.cost) == ("completed", False, None, 0.0025)
    assert made.cost_details == {
        "kind": "reported",
        "currency": "USD",
        "source": "litellm",
        "field": "_hidden_params.response_cost",
    }


def test_a_gated_call_asks_ruby_before_its_model_call_goes_and_an_ungated_one_never_asks(
    peer: Peer,
    lms: Lms,
    running: Start,
) -> None:
    engine = Engine(answers={"answer": "Shakespeare"})

    lms(standin=lm(engine))
    running(Server(peer.channel))

    gate = peer.ask(call(5, gated=True))

    assert isinstance(gate, GateCall)
    assert (gate.request, gate.pending.component, gate.pending.model, gate.pending.n) == (
        5,
        "answer",
        "standin/model",
        1,
    )
    assert [message.role for message in gate.pending.messages] == ["system", "user"]
    assert (gate.pending.settings.temperature, len(engine.requests)) == (1.0, 0)

    assert isinstance(peer.ask({"id": gate.id, "kind": "returned"}), Completed)
    assert [made.id for made in peer.calls(5)] == [gate.pending.id]

    # Answered with no callback first.
    assert isinstance(peer.ask(call(6)), Completed)


def test_a_cancelled_call_whose_code_caught_its_stop_still_answers_cancelled(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    called = dspy.Predict.__call__

    # As code that catches the stop and goes on does, such as a library's handler of BaseException.
    def caught(self: dspy.Predict, **inputs: object) -> dspy.Prediction:
        try:
            return called(self, **inputs)
        except BaseException:  # noqa: BLE001 - catching the stop is the case.
            return dspy.Prediction(answer="a partly built answer")

    monkeypatch.setattr(dspy.Predict, "__call__", caught)
    lms(standin=lm(Engine()))
    running(Server(peer.channel))
    peer.ask(call(5, gated=True))
    peer.send_json({"kind": "cancel", "of": 5})

    assert peer.reply_within(2) == Cancelled(id=5)


def test_a_call_dspy_cannot_price_carries_dspys_reason_and_no_cost(peer: Peer, lms: Lms, running: Start) -> None:
    lms(standin=lm(Engine(answers={"answer": "Shakespeare"})))
    running(Server(peer.channel))

    assert isinstance(peer.ask(call(4)), Completed)

    [made] = peer.calls(4)

    assert (made.cost, made.cost_details) == (
        None,
        {"kind": "unknown", "reason": "custom engine has no pricing provider"},
    )


# Answers DSPy's DummyLM finds by a text the prompt holds: a call's question, a direct call's prompt.
KEYED: Final[dict[str, JsonValue]] = {
    "answers": {"Hamlet": {"answer": "Shakespeare"}, "France": {"answer": "Paris"}},
}


def test_a_dummy_lm_is_built_once_for_each_request_a_direct_calls_too(
    peer: Peer,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    built: list[dummies.DummyLM] = []
    building = build.dummy_lm

    def counted(description: DummyLM, ruby: Ruby, request: int) -> dummies.DummyLM:
        built.append(building(description, ruby, request))
        return built[-1]

    monkeypatch.setattr(build, "dummy_lm", counted)
    running(Server(peer.channel))
    replies = [peer.ask(call(1, lm=KEYED)), peer.ask(call(2, lm=KEYED)), peer.ask({**generate(3), "lm": KEYED})]

    assert [reply.outputs for reply in replies if isinstance(reply, Completed | Generated)] == [
        {"answer": "Shakespeare"},
        {"answer": "Shakespeare"},
        ["<answer>\nParis\n</answer>"],
    ]
    assert len({id(each) for each in built}) == len(built) == len(replies)


def test_a_call_of_several_candidates_carries_each_as_dspy_orders_them_and_a_call_of_one_none(
    peer: Peer,
    running: Start,
) -> None:
    running(Server(peer.channel))
    replies = [peer.ask(call(6, lm={**KEYED, "copies": [{"n": 2}]})), peer.ask(call(7, lm=KEYED))]

    assert [reply.completions for reply in replies if isinstance(reply, Completed)] == [
        [Example(record={"answer": "Shakespeare"})] * 2,
        None,
    ]


def test_a_dummy_lms_call_is_dspys_own_unpriced_and_free_of_tokens(peer: Peer, running: Start) -> None:
    running(Server(peer.channel))

    assert isinstance(peer.ask(call(4, lm=KEYED)), Completed)

    [made] = peer.calls(4)

    assert (made.model, made.settings.temperature, made.settings.max_tokens) == ("dummy", 0.0, 1000)
    assert made.usage is not None
    assert (made.usage.prompt_tokens, made.usage.completion_tokens) == (0, 0)
    assert (made.cost, made.cost_details) == (
        None,
        {"kind": "unknown", "reason": "custom engine has no pricing provider"},
    )


def test_a_call_made_in_a_program_copys_callback_runs_that_copys_own_part_and_any_other_is_built_anew(
    peer: Peer,
    lms: Lms,
    running: Start,
) -> None:
    server = Server(peer.channel)
    copy = build.program(
        RubyProgram(ruby="P", parts=[part("answer", "predict")], teacher=True),
        server.ruby,
        lms=None,
    ).deepcopy()
    trace: list[tuple[object, ...]] = []

    lms(standin=lm(Engine(answers={"answer": "Paris"})))
    running(server)

    def run() -> None:
        with dspy.context(**{traffic.KEY: traffic.Exchange(7)}, trace=trace):
            copy(question="?")

    thread = threading.Thread(target=run, daemon=True)

    thread.start()
    callback = peer.reply()

    assert isinstance(callback, ProgramCall)
    assert callback.teacher is True
    assert isinstance(peer.ask(call(9, within=callback.id)), Completed)
    assert isinstance(peer.ask(call(10, component="other", within=callback.id)), Completed)

    peer.send_json({"id": callback.id, "kind": "returned", "value": "ok"})
    thread.join(WAIT)

    assert [step[0] is vars(copy)["answer"] for step in trace] == [True, False]


def test_a_dummy_lms_list_asks_ruby_for_its_requests_next_answer(peer: Peer, running: Start) -> None:
    running(Server(peer.channel))
    peer.send_json(call(5, lm={"answers": [{"answer": "Marlowe"}, {"answer": "Shakespeare"}]}))

    assert peer.reply() == NextCall(id=1, request=5)

    peer.send_json({"id": 1, "kind": "returned", "value": 1})
    reply = peer.reply()

    assert isinstance(reply, Completed)
    assert reply.outputs == {"answer": "Shakespeare"}


def test_a_reply_from_dspys_own_cache_is_marked_a_cache_hit(peer: Peer, lms: Lms, running: Start) -> None:
    engine = Engine(answers={"answer": "Shakespeare"})
    cached = dspy.LM("standin/model", engine=engine, cache=True, num_retries=0, temperature=1.0, max_tokens=1000)

    lms(standin=cached)

    # Memory only, so the test writes nothing to DSPy's disk cache.
    dspy.configure_cache(enable_disk_cache=False, enable_memory_cache=True)

    try:
        running(Server(peer.channel))
        replies = [peer.ask(call(1)), peer.ask(call(2))]
    finally:
        dspy.configure_cache()

    hits = [made.cache_hit for reply in replies if isinstance(reply, Completed) for made in peer.calls(reply.id)]

    assert hits == [False, True]
    assert len(engine.requests) == 1


def test_a_call_that_raises_fails_with_its_ancestry_and_keeps_its_spend(peer: Peer, lms: Lms, running: Start) -> None:
    error = RateLimitError("slow down, Authorization: Bearer sk-live-0123456789abcdef", provider="standin")

    lms(standin=lm(Engine(error=error)))
    running(Server(peer.channel))

    reply = peer.ask(call(4))

    assert isinstance(reply, Failed)
    assert reply.error.ancestry[:4] == ["LMRateLimitError", "LMProviderError", "LMError", "DSPyError"]
    assert reply.error.retryable
    assert "sk-live" not in reply.error.message
    [made] = peer.calls(4)

    assert made.outcome == "failed"
    assert made.error is not None
    assert made.error.ancestry[0] == "LMRateLimitError"


def test_a_request_holding_a_key_is_refused_and_nothing_runs(peer: Peer, running: Start) -> None:
    running(Server(peer.channel))

    request_id = 6
    reply = peer.ask(call(request_id, lm={"model": "openai/m", "options": {"api_key": "a secret"}}))

    assert isinstance(reply, Refused)
    assert reply.id == request_id
    assert "lm.options: holds api_key" in reply.reason


@pytest.mark.parametrize(
    ("line", "request_id", "reason"),
    [
        ("not json", None, "not JSON"),
        ('{"id": 7, "kind": "hello", "id": 7, "protocol": 1}', None, "a key is repeated"),
        ('{"id": 8, "kind": "wave"}', 8, "no kind the wire has"),
        ('{"id": 9, "kind": "hello"}', 9, "Hello needs protocol"),
        ('{"id": 10, "kind": "hello", "protocol": 1, "note": "a secret value"}', 10, "Hello has no key note"),
        ('{"id": 11, "kind": "hello", "protocol": "a secret value"}', 11, "protocol: not integer"),
    ],
)
def test_a_line_that_is_no_request_is_refused_without_quoting_it(
    peer: Peer,
    running: Start,
    line: str,
    request_id: int | None,
    reason: str,
) -> None:
    running(Server(peer.channel))

    peer.send(line)
    reply = peer.reply()

    assert isinstance(reply, Refused)
    assert reply.id == request_id
    assert reason in reply.reason
    assert "secret" not in reply.reason
    assert isinstance(peer.ask({"id": 12, "kind": "hello", "protocol": 1}), Welcome)


def test_an_output_json_cannot_carry_fails_the_call_naming_it(peer: Peer, lms: Lms, running: Start) -> None:
    lms(standin=lm(Engine(answers={"answer": "nan"})))
    running(Server(peer.channel))

    reply = peer.ask(call(15, program=predictor(answer_type="float")))

    assert isinstance(reply, Failed)
    assert reply.error.ancestry[0] == "ValueError"
    assert reply.error.message == "output answer is nan, which JSON cannot carry"


def test_a_model_call_ruby_would_refuse_is_counted_and_never_written(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    # A count below zero, which lm15 itself never lets through, stands in for any fact Ruby would refuse.
    def broken(**counts: int) -> Usage:
        return Usage(**{**counts, "prompt_tokens": -1})

    monkeypatch.setattr(facts, "Usage", broken)
    lms(standin=lm(Engine(answers={"answer": "Paris"})))
    running(Server(peer.channel))

    reply = peer.ask(call(19))

    assert isinstance(reply, Completed)
    assert (reply.outputs, peer.calls(19), reply.unrecorded) == ({"answer": "Paris"}, [], 1)
    assert isinstance(peer.ask({"id": 20, "kind": "hello", "protocol": 1}), Welcome)


def test_a_reply_ruby_would_refuse_fails_only_its_own_request(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    # Outputs that are no mapping stand in for any reply Ruby would refuse.
    def broken(_: dspy.Prediction) -> dict[str, JsonValue]:
        return cast("dict[str, JsonValue]", ["not a mapping"])

    monkeypatch.setattr(conversion, "outputs", broken)
    lms(standin=lm(Engine()))
    running(Server(peer.channel))

    reply = peer.ask(call(22))

    assert isinstance(reply, Failed)
    assert (reply.error.ancestry, reply.error.message) == (["Mismatch"], "outputs: not values")
    assert (len(peer.calls(22)), reply.unrecorded) == (1, 0)


@pytest.mark.parametrize("internal", ["_leaf", "_settings"])
def test_a_fact_the_recorder_cannot_read_is_counted_never_raised_into_dspy(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
    internal: str,
) -> None:
    def moved(*_: object) -> None:
        message = "an internal DSPy moved"

        raise KeyError(message)

    monkeypatch.setattr(facts, internal, moved)
    lms(standin=lm(Engine(answers={"answer": "Paris"})))
    running(Server(peer.channel))

    reply = peer.ask(call(21))

    assert isinstance(reply, Completed)
    assert (reply.outputs, peer.calls(21), reply.unrecorded) == ({"answer": "Paris"}, [], 1)


def test_a_direct_call_whose_facts_cannot_be_read_counts_its_call_unrecorded(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    def moved(*_: object) -> None:
        message = "an internal DSPy moved"

        raise KeyError(message)

    monkeypatch.setattr(facts, "_leaf", moved)
    lms(standin=lm(Engine(raw="Paris.")))
    running(Server(peer.channel))

    reply = peer.ask(generate(23))

    assert isinstance(reply, Generated)
    assert (reply.outputs, peer.calls(23), reply.unrecorded) == (["Paris."], [], 1)


@pytest.mark.parametrize("kind", ["call", "generate", "own"])
def test_dspys_history_keeps_no_more_calls_than_the_server_has_threads(
    peer: Peer,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
    kind: str,
) -> None:
    threads = 2
    client: dict[str, JsonValue] = {"model": "openai/m", "options": {}}
    kept = lm(Engine(answers={"answer": "Paris"}))

    def built(_: LM) -> dspy.LM:
        return kept

    monkeypatch.setattr(build, "lm", built)
    monkeypatch.setattr(base_lm, "GLOBAL_HISTORY", [])
    monkeypatch.setattr(base_lm, "MAX_HISTORY_SIZE", base_lm.MAX_HISTORY_SIZE)
    keep_history(threads)
    running(Server(peer.channel, threads=threads))

    # A predictor's call or a direct one, each on the LM the server keeps for the client's description.
    for request_id in range(1, 4 * threads):
        asked: dict[str, JsonValue] = (
            call(request_id, lm=client) if kind == "call" else {**generate(request_id), "lm": client}
        )

        # Else the predictor's own, the LM it holds, with none in force.
        if kind == "own":
            asked = call(request_id, program={**predictor(), "lm": client})

            del asked["lm"]

        assert isinstance(peer.ask(asked), Completed | Generated)

    assert (len(kept.history), len(base_lm.GLOBAL_HISTORY)) == (threads, threads)


@pytest.mark.usefixtures("configured")
def test_a_request_is_marked_answered_before_its_reply_is_written(
    peer: Peer,
    lms: Lms,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    exchanges: list[traffic.Exchange | None] = []
    finished_at_reply: list[bool] = []
    write = peer.channel.write

    class Grab(BaseCallback):
        """A callback that keeps the exchange of each call's request."""

        def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
            """Keep the exchange."""
            del call_id, instance, inputs
            exchanges.append(traffic.current())

    def writing(line: str) -> None:
        if json.loads(line)["kind"] == "completed":
            finished_at_reply.extend(each is not None and each.finished for each in exchanges)

        write(line)

    dspy.configure(callbacks=[Grab()])
    monkeypatch.setattr(peer.channel, "write", writing)
    lms(standin=lm(Engine()))
    running(Server(peer.channel))

    assert isinstance(peer.ask(call(23)), Completed)
    assert finished_at_reply == [True]


class Escape(BaseException):
    """A BaseException no request catches, so it ends the server, as a KeyboardInterrupt would."""


def test_a_base_exception_ends_the_run_and_a_call_still_queued_never_starts(peer: Peer, lms: Lms) -> None:
    slow_gate, fatal_gate = threading.Event(), threading.Event()
    slow, fatal, queued = Engine(gate=slow_gate), Engine(error=Escape("fatal"), gate=fatal_gate), Engine()
    server = Server(peer.channel, threads=2)
    reading = ThreadPoolExecutor(1)

    lms(slow=lm(slow), fatal=lm(fatal), queued=lm(queued))
    run = reading.submit(server.run)

    try:
        peer.send_json(call(1, lm={"model": "slow", "options": {}}))
        peer.send_json(call(2, lm={"model": "fatal", "options": {}}))
        wait_until(lambda: slow.requests and fatal.requests)
        peer.send_json(call(3, lm={"model": "queued", "options": {}}))

        # Answered as its line is read, so the call sent before it waits on the pool by then.
        assert isinstance(peer.ask({"id": 4, "kind": "describe", "predictor": predictor()}), Described)

        fatal_gate.set()

        assert isinstance(run.exception(WAIT), Escape)

        slow_gate.set()

        assert isinstance(peer.reply(), Completed)
    finally:
        fatal_gate.set()
        slow_gate.set()
        peer.end()
        reading.shutdown()
        shut(server)
        peer.channel.close()

    assert queued.requests == []


def test_each_server_keeps_its_own_lms_so_two_build_two_for_one_description(
    peer: Peer,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    built: list[str] = []
    other = Peer.opened()

    def counted(description: LM) -> dspy.LM:
        built.append(description.model)

        return lm(Engine(answers={"answer": "Shakespeare"}))

    monkeypatch.setattr(build, "lm", counted)
    running(Server(peer.channel))
    second = running(Server(other.channel))

    replies = [peer.ask(call(1)), peer.ask(call(2)), other.ask(call(3))]

    other.end()
    second.join(WAIT)
    other.channel.close()

    assert [type(each) for each in replies] == [Completed, Completed, Completed]
    assert built == ["standin", "standin"]


def test_a_compile_replies_with_what_it_gave_its_lm_built_for_it_alone_never_from_the_table(
    peer: Peer,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    built: list[str] = []

    def counted(description: LM) -> dspy.LM:
        built.append(description.model)

        return lm(Engine(answers={"answer": "Shakespeare"}))

    monkeypatch.setattr(build, "lm", counted)
    running(Server(peer.channel))

    replies = [peer.ask(call(1)), peer.ask(compile_request(2)), peer.ask(compile_request(3)), peer.ask(call(4))]
    compiled = replies[1]

    assert isinstance(compiled, Compiled)
    assert [each.record for each in compiled.state.predictors[0].demos] == [{"question": "?", "answer": "!"}]
    assert built == ["standin", "standin", "standin"]


def test_a_compile_ruby_cannot_hold_replies_unfit(peer: Peer, running: Start, monkeypatch: pytest.MonkeyPatch) -> None:
    reason = "a Ruby program cannot hold the compiled predict's lm"

    def unfit(*_: object) -> ProgramState:
        raise state.UnfitError(reason)

    monkeypatch.setattr(state, "read", unfit)
    running(Server(peer.channel))

    assert peer.ask(compile_request(1)) == Unfit(id=1, reason=reason)
