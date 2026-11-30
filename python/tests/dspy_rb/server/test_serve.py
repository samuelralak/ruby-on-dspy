"""The server: every request kind, every outcome, a host's own setup, concurrency, and the end of serving."""

import json
import threading
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from typing import Final, cast

import dspy
import pytest
from dspy.clients import base_lm
from dspy.lm15 import RateLimitError, Request, Response
from dspy.utils import dummies
from dspy.utils.callback import BaseCallback

from dspy_rb import current_component, serve
from dspy_rb.server import build, conversion, facts, traffic
from dspy_rb.server.ruby import Ruby
from dspy_rb.server.serve import Server, keep_history
from dspy_rb.values import Hosting
from dspy_rb.wire.shapes import (
    LM,
    PROTOCOL,
    Completed,
    Described,
    DummyLM,
    Failed,
    Generated,
    JsonValue,
    Loaded,
    NextCall,
    Permuted,
    Refused,
    Stopped,
    ToolCall,
    ToolDescribed,
    Usage,
    Welcome,
)
from tests.support.bounds import WAIT, wait_until
from tests.support.engine import Engine, lm, text
from tests.support.peer import Peer, Start
from tests.support.programs import predictor

THREADS = 8
CALLS = 16

# A host's deadline short enough that a test waits it out at once.
KEPT = 0.2


class Escape(BaseException):
    """A BaseException the host did not declare a stop."""


class Stop(BaseException):
    """A host's stop, a BaseException as the pilot's RunStop is."""

    def __init__(self, reason: str, code: int) -> None:
        """Carry the stop's reason and code."""
        super().__init__(reason)
        self.reason = reason
        self.code = code


@dataclass
class Booming(Engine):
    """An engine that raises what is no stop for a question holding "boom", and answers the rest."""

    asked: list[str] = field(default_factory=list[str])

    def complete(self, request: Request) -> Response:
        """Note the question, then raise or answer."""
        self.asked.append(text(request))

        if "boom" in text(request):
            message = "not a stop"

            raise Escape(message)

        return super().complete(request)


def hosted(engine: Engine, *, client_lms: bool = True) -> Hosting:
    """Host `engine`'s LM as "standin", with Stop as its stop."""
    return Hosting(lms={"standin": lm(engine)}, stops=(Stop,), client_lms=client_lms, deadline=WAIT)


def test_a_host_runs_only_its_own_lms_unless_it_says_otherwise() -> None:
    """A host that says nothing of client LMs refuses them, since it holds the money."""
    assert Hosting(lms={}, deadline=WAIT).client_lms is False


def call(request_id: int, **changes: JsonValue) -> dict[str, JsonValue]:
    """Make a call request on the host's LM with the chat adapter."""
    return {
        "id": request_id,
        "kind": "call",
        "predictor": predictor(),
        "component": "answer",
        "lm": {"host": "standin"},
        "adapter": {"kind": "chat", "options": {}},
        "inputs": {"question": "Who wrote Hamlet?"},
        **changes,
    }


def generate(request_id: int, **options: JsonValue) -> dict[str, JsonValue]:
    """Make a direct call of the host's LM, with DSPy's options for it."""
    return {
        "id": request_id,
        "kind": "generate",
        "lm": {"host": "standin"},
        "prompt": "What is the capital of France?",
        "options": options,
    }


def test_hello_welcomes_with_versions_and_no_host(peer: Peer, running: Start) -> None:
    """A spawned server's welcome names its versions, and no host."""
    running(Server(peer.channel))

    reply = peer.ask({"id": 1, "kind": "hello", "protocol": 1})

    assert isinstance(reply, Welcome)
    assert (reply.id, reply.protocol, reply.package, reply.dspy) == (1, PROTOCOL, "0.1.0", "3.5.0")
    assert reply.python.startswith("3.12.")
    assert reply.host is None


def test_hello_in_attach_mode_names_the_hosts_lms_and_threads(peer: Peer, running: Start) -> None:
    """An attached server's welcome gives Ruby the host's LMs and threads."""
    running(Server(peer.channel, threads=THREADS, hosting=hosted(Engine())))

    reply = peer.ask({"id": 1, "kind": "hello", "protocol": 1})

    assert isinstance(reply, Welcome)
    assert reply.host is not None
    assert (reply.host.lms, reply.host.threads) == (["standin"], THREADS)


def test_describe_reads_back_dspys_default_instruction(peer: Peer, running: Start) -> None:
    """A described predictor with no instructions gives DSPy's own default, read from DSPy."""
    running(Server(peer.channel))

    reply = peer.ask({"id": 2, "kind": "describe", "predictor": predictor(kind="chain_of_thought")})

    assert reply == Described(id=2, instruction="Given the fields `question`, produce the fields `answer`.")


def test_describe_is_answered_while_every_pool_thread_is_busy(peer: Peer, running: Start) -> None:
    """A describe never waits behind the calls that fill the pool."""
    gate = threading.Event()
    engine = Engine(gate=gate)

    running(Server(peer.channel, threads=1, hosting=hosted(engine)))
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
    running: Start,
) -> None:
    """A permute, as a describe, never waits behind the calls that fill the pool; a load waits its turn on it."""
    gate = threading.Event()
    engine = Engine(gate=gate)

    running(Server(peer.channel, threads=1, hosting=hosted(engine)))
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


def test_a_call_completes_with_its_outputs_and_each_model_calls_facts(peer: Peer, running: Start) -> None:
    """A call gives its outputs, after one Call per model call, with what was sent, what came back and its cost."""
    running(Server(peer.channel, hosting=hosted(Engine(answers={"answer": "Shakespeare"}, cost=0.0025))))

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


def test_a_call_dspy_cannot_price_carries_dspys_reason_and_no_cost(peer: Peer, running: Start) -> None:
    """A call of an engine DSPy has no price for gives no cost, and the details DSPy gives for it, as it holds them."""
    running(Server(peer.channel, hosting=hosted(Engine(answers={"answer": "Shakespeare"}))))

    assert isinstance(peer.ask(call(4)), Completed)

    [made] = peer.calls(4)

    assert (made.cost, made.cost_details) == (
        None,
        {"kind": "unknown", "reason": "custom engine has no pricing provider"},
    )


def test_a_direct_call_gives_dspys_outputs_its_options_whole_and_one_call_of_no_predictor(
    peer: Peer,
    running: Start,
) -> None:
    """A direct call gives DSPy's list, a candidate an output, after its one Call: no component, no instruction."""
    engine = Engine(raw="Paris.", cost=0.0025)

    running(Server(peer.channel, hosting=hosted(engine)))

    reply = peer.ask(generate(5, n=2, temperature=0.5, rollout_id=1, cache=False))

    assert isinstance(reply, Generated)
    assert (reply.outputs, reply.unrecorded, reply.running) == (["Paris.", "Paris."], 0, 0)
    [made] = peer.calls(5)

    assert (made.component, made.instruction, made.model, made.outcome) == (None, None, "standin/model", "completed")
    assert [(message.role, message.text) for message in made.messages] == [
        ("user", "What is the capital of France?"),
        ("assistant", "Paris."),
        ("assistant", "Paris."),
    ]
    assert made.usage is not None
    assert (made.usage.prompt_tokens, made.settings.temperature, made.cost) == (80, 0.5, 0.005)
    assert len(engine.requests) == len(reply.outputs)


def test_a_direct_call_dspy_refuses_fails_as_in_python(peer: Peer, running: Start) -> None:
    """A direct call with DSPy's removed messages= fails with DSPy's own error; no model call is made or counted."""
    engine = Engine(raw="Paris.")

    running(Server(peer.channel, hosting=hosted(engine)))

    reply = peer.ask(generate(6, messages=[{"role": "user", "content": "Hi"}]))

    assert isinstance(reply, Failed)
    assert reply.error.ancestry[0] == "TypeError"
    assert "lm(messages=[...]) was removed" in reply.error.message
    assert (engine.requests, reply.unrecorded, reply.running) == ([], 0, 0)


# Answers DSPy's DummyLM finds by a text the prompt holds: a call's question, a direct call's prompt.
KEYED: Final[dict[str, JsonValue]] = {
    "answers": {"Hamlet": {"answer": "Shakespeare"}, "France": {"answer": "Paris"}},
}


def test_a_dummy_lm_is_built_once_for_each_request_a_direct_calls_too(
    peer: Peer,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Each request builds its own DummyLM, once, though two describe it alike, since it opens no connection to keep."""
    built: list[dummies.DummyLM] = []
    building = build.dummy_lm

    def counted(description: DummyLM, ruby: Ruby) -> dummies.DummyLM:
        built.append(building(description, ruby))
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


def test_a_direct_call_runs_under_the_adapter_it_names_which_a_dummy_lm_formats_by(peer: Peer, running: Start) -> None:
    """A direct call's adapter is put in force, as DSPy's lm(prompt) runs under settings.adapter: a DummyLM reads it."""
    running(Server(peer.channel))

    reply = peer.ask({**generate(6), "lm": KEYED, "adapter": {"kind": "json", "options": {}}})

    assert isinstance(reply, Generated)
    assert reply.outputs == ['{\n  "answer": "Paris"\n}']


def test_a_dummy_lms_call_is_dspys_own_unpriced_and_free_of_tokens(peer: Peer, running: Start) -> None:
    """A DummyLM call is recorded as DSPy makes it: model dummy, its settings DSPy's, no tokens, and no price."""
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


def test_a_dummy_lms_list_asks_ruby_for_its_requests_next_answer(peer: Peer, running: Start) -> None:
    """A list's DummyLM asks Ruby for the index of its request's next answer, and answers with the one there."""
    running(Server(peer.channel))
    peer.send_json(call(5, lm={"answers": [{"answer": "Marlowe"}, {"answer": "Shakespeare"}]}))

    assert peer.reply() == NextCall(id=1, request=5)

    peer.send_json({"id": 1, "kind": "returned", "value": 1})
    reply = peer.reply()

    assert isinstance(reply, Completed)
    assert reply.outputs == {"answer": "Shakespeare"}


def test_a_reply_from_dspys_own_cache_is_marked_a_cache_hit(peer: Peer, running: Start) -> None:
    """A repeated call DSPy answers from its memory cache is marked, so its spend is not counted twice."""
    engine = Engine(answers={"answer": "Shakespeare"})
    cached = dspy.LM("standin/model", engine=engine, cache=True, num_retries=0, temperature=1.0, max_tokens=1000)
    hosting = Hosting(lms={"standin": cached}, stops=(Stop,), client_lms=True, deadline=WAIT)

    # Memory only, so the test writes nothing to DSPy's disk cache.
    dspy.configure_cache(enable_disk_cache=False, enable_memory_cache=True)

    try:
        running(Server(peer.channel, hosting=hosting))
        replies = [peer.ask(call(1)), peer.ask(call(2))]
    finally:
        dspy.configure_cache()

    hits = [made.cache_hit for reply in replies if isinstance(reply, Completed) for made in peer.calls(reply.id)]

    assert hits == [False, True]
    assert len(engine.requests) == 1


def test_a_call_that_raises_fails_with_its_ancestry_and_keeps_its_spend(peer: Peer, running: Start) -> None:
    """A provider's error comes back as failed, with DSPy's class and bases, scrubbed, and the failed call."""
    error = RateLimitError("slow down, Authorization: Bearer sk-live-0123456789abcdef", provider="standin")

    running(Server(peer.channel, hosting=hosted(Engine(error=error))))

    reply = peer.ask(call(4))

    assert isinstance(reply, Failed)
    assert reply.error.ancestry[:4] == ["LMRateLimitError", "LMProviderError", "LMError", "DSPyError"]
    assert reply.error.retryable
    assert "sk-live" not in reply.error.message
    [made] = peer.calls(4)

    assert made.outcome == "failed"
    assert made.error is not None
    assert made.error.ancestry[0] == "LMRateLimitError"


def test_a_hosts_stop_is_stopped_with_its_class_and_attributes(peer: Peer, running: Start) -> None:
    """A declared stop comes back as stopped, never failed, with the calls made before it."""
    running(Server(peer.channel, hosting=hosted(Engine(error=Stop("the cap is reached", 75)))))

    reply = peer.ask(call(5))

    assert isinstance(reply, Stopped)
    assert reply.stop.python_class == "Stop"
    assert reply.stop.attributes == {"reason": "the cap is reached", "code": 75}
    assert [made.outcome for made in peer.calls(5)] == ["failed"]


@pytest.mark.parametrize(
    ("hosting", "changes", "reason"),
    [
        (None, {}, "no host LM named standin"),
        (hosted(Engine(), client_lms=False), {"lm": {"model": "openai/m", "options": {}}}, "only its own LMs"),
        (hosted(Engine(), client_lms=False), {"lm": {"answers": []}}, "only its own LMs"),
        (None, {"lm": {"model": "openai/m", "options": {"api_key": "a secret"}}}, "lm.options: holds api_key"),
    ],
)
def test_a_request_the_server_will_not_run_is_refused(
    peer: Peer,
    running: Start,
    hosting: Hosting | None,
    changes: dict[str, JsonValue],
    reason: str,
) -> None:
    """A host LM it lacks, a client LM a host refuses, or a key in a request is refused, and nothing runs."""
    running(Server(peer.channel, hosting=hosting))

    request_id = 6
    reply = peer.ask(call(request_id, **changes))

    assert isinstance(reply, Refused)
    assert reply.id == request_id
    assert reason in reply.reason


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
    """A bad line gets one refusal, under its id when it has one, saying where and why but never the value."""
    running(Server(peer.channel))

    peer.send(line)
    reply = peer.reply()

    assert isinstance(reply, Refused)
    assert reply.id == request_id
    assert reason in reply.reason
    assert "secret" not in reply.reason
    assert isinstance(peer.ask({"id": 12, "kind": "hello", "protocol": 1}), Welcome)


@pytest.mark.usefixtures("host_config")
def test_a_hosts_callbacks_keep_firing_and_read_the_component(peer: Peer, running: Start) -> None:
    """A host's configured callbacks still see each call, and its component through current_component."""
    seen: list[tuple[str | None, bool, BaseException | None]] = []

    class HostCallback(BaseCallback):
        """A host's own callback."""

        def on_lm_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None:
            """Note the call's component, whether it gave outputs, and its error."""
            seen.append((current_component(), bool(call_id) and outputs is not None, exception))

    dspy.configure(callbacks=[HostCallback()])
    running(Server(peer.channel, hosting=hosted(Engine())))

    reply = peer.ask(call(13))

    assert isinstance(reply, Completed)
    assert seen == [("answer", True, None)]


@pytest.mark.usefixtures("host_config")
def test_a_call_without_an_adapter_leaves_the_hosts_own(peer: Peer, running: Start) -> None:
    """A call naming no adapter runs under the host's configured one, not DSPy's implicit XML adapter."""
    dspy.configure(adapter=dspy.ChatAdapter())
    running(Server(peer.channel, hosting=hosted(Engine(answers={"answer": "Paris"}))))
    request = call(14)

    del request["adapter"]

    reply = peer.ask(request)

    assert isinstance(reply, Completed)
    assert reply.outputs == {"answer": "Paris"}


def test_sixteen_calls_on_eight_threads_each_carry_only_their_own(peer: Peer, running: Start) -> None:
    """Concurrent calls with their own instructions each get only their own model call and raw text."""
    engine = Engine()

    running(Server(peer.channel, threads=THREADS, hosting=hosted(engine)))

    for request_id in range(1, CALLS + 1):
        peer.send_json(call(request_id, predictor=predictor(instructions=f"Answer as number {request_id}.")))

    replies = [peer.reply() for _ in range(CALLS)]

    assert sorted(reply.id for reply in replies if isinstance(reply, Completed)) == list(range(1, CALLS + 1))

    for reply in replies:
        assert isinstance(reply, Completed)
        assert [made.instruction for made in peer.calls(reply.id)] == [f"Answer as number {reply.id}."]

    assert len(engine.requests) == CALLS


def test_an_output_json_cannot_carry_fails_the_call_naming_it(peer: Peer, running: Start) -> None:
    """An output JSON cannot carry fails the call, naming the field, rather than spoiling the reply line."""
    running(Server(peer.channel, hosting=hosted(Engine(answers={"answer": "nan"}))))

    reply = peer.ask(call(15, predictor=predictor(answer_type="float")))

    assert isinstance(reply, Failed)
    assert reply.error.ancestry[0] == "ValueError"
    assert reply.error.message == "output answer is nan, which JSON cannot carry"


def test_a_model_call_ruby_would_refuse_is_counted_and_never_written(
    peer: Peer,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """A call whose facts break the definition is counted unrecorded, and its request still completes."""

    # A count below zero, which lm15 itself never lets through, stands in for any fact Ruby would refuse.
    def broken(**counts: int) -> Usage:
        return Usage(**{**counts, "prompt_tokens": -1})

    monkeypatch.setattr(facts, "Usage", broken)
    running(Server(peer.channel, hosting=hosted(Engine(answers={"answer": "Paris"}))))

    reply = peer.ask(call(19))

    assert isinstance(reply, Completed)
    assert (reply.outputs, peer.calls(19), reply.unrecorded) == ({"answer": "Paris"}, [], 1)
    assert isinstance(peer.ask({"id": 20, "kind": "hello", "protocol": 1}), Welcome)


def test_a_reply_ruby_would_refuse_fails_only_its_own_request(
    peer: Peer,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """A reply that breaks the definition is answered as failed, naming where, keeping its counts."""

    # Outputs that are no mapping stand in for any reply Ruby would refuse.
    def broken(_: dspy.Prediction) -> dict[str, JsonValue]:
        return cast("dict[str, JsonValue]", ["not a mapping"])

    monkeypatch.setattr(conversion, "outputs", broken)
    running(Server(peer.channel, hosting=hosted(Engine())))

    reply = peer.ask(call(22))

    assert isinstance(reply, Failed)
    assert (reply.error.ancestry, reply.error.message) == (["Mismatch"], "outputs: not values")
    assert (len(peer.calls(22)), reply.unrecorded) == (1, 0)


@pytest.mark.parametrize("internal", ["_leaf", "_settings"])
def test_a_fact_the_recorder_cannot_read_is_counted_never_raised_into_dspy(
    peer: Peer,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
    internal: str,
) -> None:
    """An internal the recorder reads that fails, at a call's start or its end, leaves the call counted unrecorded."""

    def moved(*_: object) -> None:
        message = "an internal DSPy moved"

        raise KeyError(message)

    monkeypatch.setattr(facts, internal, moved)
    running(Server(peer.channel, hosting=hosted(Engine(answers={"answer": "Paris"}))))

    reply = peer.ask(call(21))

    assert isinstance(reply, Completed)
    assert (reply.outputs, peer.calls(21), reply.unrecorded) == ({"answer": "Paris"}, [], 1)


def test_a_direct_call_whose_facts_cannot_be_read_counts_its_call_unrecorded(
    peer: Peer,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """A direct call's reply carries the count of its calls the recorder could not read, as a predictor call's does."""

    def moved(*_: object) -> None:
        message = "an internal DSPy moved"

        raise KeyError(message)

    monkeypatch.setattr(facts, "_leaf", moved)
    running(Server(peer.channel, hosting=hosted(Engine(raw="Paris."))))

    reply = peer.ask(generate(23))

    assert isinstance(reply, Generated)
    assert (reply.outputs, peer.calls(23), reply.unrecorded) == (["Paris."], [], 1)


@pytest.mark.parametrize("kind", ["call", "generate"])
def test_dspys_history_keeps_no_more_calls_than_the_server_has_threads(
    peer: Peer,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
    kind: str,
) -> None:
    """A long-lived server keeps at most `threads` calls of DSPy's history, globally and on each LM it keeps."""
    threads = 2
    client: dict[str, JsonValue] = {"model": "openai/m", "options": {}}
    kept = lm(Engine(answers={"answer": "Paris"}))

    def built(_: LM) -> dspy.LM:
        return kept

    monkeypatch.setattr(build, "_lm", built)
    monkeypatch.setattr(base_lm, "GLOBAL_HISTORY", [])
    monkeypatch.setattr(base_lm, "MAX_HISTORY_SIZE", base_lm.MAX_HISTORY_SIZE)
    keep_history(threads)
    running(Server(peer.channel, threads=threads))

    # A predictor's call or a direct one, each on the LM the server keeps for the client's description.
    for request_id in range(1, 4 * threads):
        asked: dict[str, JsonValue] = (
            call(request_id, lm=client) if kind == "call" else {**generate(request_id), "lm": client}
        )

        assert isinstance(peer.ask(asked), Completed | Generated)

    assert (len(kept.history), len(base_lm.GLOBAL_HISTORY)) == (threads, threads)


def test_serve_returns_once_the_calls_in_flight_have_replied(peer: Peer) -> None:
    """At the end of input, a host's serve waits for the calls in flight to reply, then returns."""
    gate = threading.Event()
    engine = Engine(gate=gate)
    serving = threading.Thread(target=serve, args=(peer.channel, hosted(engine)), daemon=True)

    serving.start()
    peer.send_json(call(16))

    wait_until(lambda: engine.requests)

    peer.end()
    serving.join(0.5)
    assert serving.is_alive()
    gate.set()
    serving.join(5)

    assert not serving.is_alive()
    assert isinstance(peer.reply(), Completed)


def test_a_base_exception_that_is_no_stop_ends_serve_and_reaches_the_host_at_once(peer: Peer) -> None:
    """A BaseException the host did not declare a stop ends serve at once and is raised to the host."""
    with ThreadPoolExecutor(1) as host:
        hosting = host.submit(serve, peer.channel, hosted(Engine(error=Escape("not a stop"))))

        peer.send_json(call(17))

        try:
            escaped = hosting.exception(timeout=5)
        except TimeoutError:
            # A server still serving would keep this test waiting: it is stopped, so the test fails instead.
            peer.channel.stop()
            raise

        assert isinstance(escaped, Escape)


def test_a_failing_serve_waits_for_the_call_running_starts_none_queued_and_writes_nothing_after(peer: Peer) -> None:
    """A fault ends serve once the call running has replied; a queued call never starts, nor is anything written."""
    gate = threading.Event()
    engine = Booming(gate=gate)

    with ThreadPoolExecutor(1) as host:
        serving = host.submit(serve, peer.channel, hosted(engine), threads=2)

        try:
            peer.send_json(call(1, inputs={"question": "slow"}))

            wait_until(lambda: engine.asked)

            peer.send_json(call(2, inputs={"question": "boom"}))
            peer.send_json(call(3, inputs={"question": "queued"}))

            with pytest.raises(TimeoutError):
                serving.exception(timeout=0.5)

            gate.set()

            assert isinstance(serving.exception(timeout=5), Escape)
        finally:
            # A server still serving would keep this test waiting: its input ends, so the test fails instead.
            gate.set()
            peer.end()

    assert [reply.id for reply in peer.rest()] == [1]
    assert [("slow" in asked, "boom" in asked) for asked in engine.asked] == [(True, False), (False, True)]


@pytest.mark.usefixtures("host_config")
def test_a_request_is_marked_answered_before_its_reply_is_written(
    peer: Peer,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """From the moment its reply is on its way, nothing more starts for the request."""
    exchanges: list[traffic.Exchange | None] = []
    finished_at_reply: list[bool] = []
    write = peer.channel.write

    class Grab(BaseCallback):
        """A host's callback that keeps the exchange of each call's request."""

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
    running(Server(peer.channel, hosting=hosted(Engine())))

    assert isinstance(peer.ask(call(23)), Completed)
    assert finished_at_reply == [True]


@pytest.mark.usefixtures("host_config")
def test_a_host_start_hook_raising_its_stop_leaks_no_slot(peer: Peer, running: Start) -> None:
    """A stop a host raises as a call starts gives back the slot its frame took for that call, so later calls run."""
    stopped: list[str] = []

    class Stopping(BaseCallback):
        """A host's callback that stops the first call it sees start, as a ledger stops one past its cap."""

        def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
            """Stop the first call."""
            del instance, inputs

            if not stopped:
                stopped.append(call_id)
                reason = "the cap is reached"

                raise Stop(reason, 75)

    # One slot: a leaked one would leave the second call waiting for good.
    dspy.configure(callbacks=[Stopping()])
    running(Server(peer.channel, threads=1, hosting=hosted(Engine(answers={"answer": "Paris"}))))

    assert isinstance(peer.ask(call(24)), Stopped)
    assert isinstance(peer.ask(call(25)), Completed)


@pytest.mark.usefixtures("host_config")
def test_a_stop_an_lms_own_callback_raises_keeps_no_slot(peer: Peer, running: Start) -> None:
    """A call's frame holds its slot from before its first hook, so a stop any hook raises gives it back."""
    stopped: list[str] = []

    class Stopping(BaseCallback):
        """An LM's own callback that stops the first call it sees start, as a ledger stops one past its cap."""

        def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
            """Stop the first call."""
            del instance, inputs

            if not stopped:
                stopped.append(call_id)
                reason = "the cap is reached"

                raise Stop(reason, 75)

    # One slot: one a stop kept would fail the next call once the host's deadline has passed.
    model = lm(Engine(answers={"answer": "Paris"}), callbacks=[Stopping()])
    hosting = Hosting(lms={"standin": model}, stops=(Stop,), deadline=KEPT)

    running(Server(peer.channel, threads=1, hosting=hosting))

    stopped_reply = peer.ask(call(32))

    assert isinstance(stopped_reply, Stopped)
    assert (stopped_reply.unrecorded, stopped_reply.running) == (0, 0)
    assert isinstance(peer.ask(call(33)), Completed)


@pytest.mark.usefixtures("host_config")
def test_a_host_start_hook_raising_an_error_leaves_its_call_holding_its_slot(peer: Peer, running: Start) -> None:
    """DSPy logs a host's error as a call starts and makes the call, which holds its slot to its end."""
    gate = threading.Event()
    engine = Engine(gate=gate, answers={"answer": "Paris"})

    class Raising(BaseCallback):
        """A host's callback whose start fails, as a buggy meter's would."""

        def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
            """Fail."""
            del call_id, instance, inputs
            message = "a meter's own fault"

            raise ValueError(message)

    dspy.configure(callbacks=[Raising()])
    server = Server(peer.channel, threads=1, hosting=hosted(engine))
    slots = server.slots

    running(server)
    peer.send_json(call(27))
    wait_until(lambda: engine.requests)

    assert slots is not None

    held = slots.free == 0

    gate.set()

    assert (held, isinstance(peer.reply(), Completed)) == (True, True)


@pytest.mark.usefixtures("host_config")
def test_a_hosts_callback_finds_and_removes_itself_by_equality_while_a_request_runs(peer: Peer, running: Start) -> None:
    """A host's callback is in DSPy's list as itself while a request runs, so a host finds it there by equality."""
    seen: list[tuple[bool, bool]] = []

    class Finding(BaseCallback):
        """A host's callback that looks for itself among the callbacks in force, as a host's own code may."""

        def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
            """Note whether it is in the callbacks, hashed as itself, and whether a copy of them can drop it."""
            del call_id, instance, inputs
            callbacks = list(dspy.settings.callbacks)
            found = [each for each in callbacks if each == self]
            hashed = [hash(each) == hash(self) for each in found]

            callbacks.remove(self)
            seen.append((self in found and hashed == [True], self not in callbacks))

    host = Finding()

    dspy.configure(callbacks=[host])
    running(Server(peer.channel, hosting=hosted(Engine(answers={"answer": "Paris"}))))

    assert isinstance(peer.ask(call(28)), Completed)
    assert seen == [(True, True)]


@pytest.mark.usefixtures("host_config")
def test_a_hosts_change_to_the_callbacks_in_force_outlives_its_request(peer: Peer, running: Start) -> None:
    """A host's callback that takes itself off DSPy's list and puts another on: the change lasts, as on DSPy's own."""
    starts: list[str] = []

    class Added(BaseCallback):
        """A host's callback another puts on the list."""

        def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
            """Note the start."""
            del call_id, instance, inputs
            starts.append("added")

    class Swapping(BaseCallback):
        """A host's callback that, as a call starts, takes itself off the callbacks in force and puts another on."""

        def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
            """Note the start, then swap."""
            del call_id, instance, inputs
            starts.append("swapping")
            dspy.settings.callbacks.remove(self)
            dspy.settings.callbacks.append(added)

    added = Added()

    dspy.configure(callbacks=[Swapping()])
    running(Server(peer.channel, hosting=hosted(Engine(answers={"answer": "Paris"}))))

    assert isinstance(peer.ask(call(34)), Completed)
    assert isinstance(peer.ask(call(35)), Completed)
    assert (starts, dspy.settings.callbacks) == (["swapping", "added"], [added])


@dataclass
class Failing(Engine):
    """An engine that fails a question holding "boom", once `ready` is set, and answers the rest."""

    ready: threading.Event = field(default_factory=threading.Event)

    def complete(self, request: Request) -> Response:
        """Fail a booming question after waiting, within a bound, for `ready`; answer any other."""
        if "boom" not in text(request):
            return super().complete(request)

        self.ready.wait(WAIT)
        message = "the model failed"

        raise ValueError(message)


@pytest.mark.usefixtures("host_config")
def test_a_slot_is_held_to_its_calls_end_though_its_request_answers_first(peer: Peer, running: Start) -> None:
    """An evaluate's leftover call, in a host's start hook as the evaluate answers, keeps its slot to its end."""
    engine = Failing(answers={"answer": "Paris"})
    hold = threading.Event()

    class Holding(BaseCallback):
        """A host's callback that holds the call for one question in its start, as a slow ledger would."""

        def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
            """Hold the call for "held", saying it is held."""
            del call_id, instance
            prompt = inputs.get("prompt")

            if isinstance(prompt, Request) and "held" in text(prompt):
                engine.ready.set()
                hold.wait(WAIT)

    dspy.configure(callbacks=[Holding()])
    server = Server(peer.channel, threads=2, hosting=hosted(engine))
    slots = server.slots

    running(server)

    # The booming row fails once the held row has its slot, and max_errors ends the evaluate.
    peer.send_json(
        {
            "id": 26,
            "kind": "evaluate",
            "program": predictor(),
            "devset": [
                {"record": {"question": "held?", "answer": "Paris"}, "input_keys": ["question"]},
                {"record": {"question": "boom?", "answer": "Paris"}, "input_keys": ["question"]},
            ],
            "metric": {"name": "answer_exact_match"},
            "lm": {"host": "standin"},
            "adapter": {"kind": "chat", "options": {"use_json_adapter_fallback": False}},
            "options": {"num_threads": 2, "max_errors": 1},
            "overrides": {},
        },
    )

    assert isinstance(peer.reply(), Failed)
    assert slots is not None

    free = slots.free

    hold.set()
    wait_until(lambda: slots.free == server.threads)

    assert free == 1


LOOKUP: dict[str, JsonValue] = {
    "name": "lookup",
    "desc": "Look a key up.",
    "args": [{"name": "key", "type": "str", "required": False, "default": "Paris"}],
}


def test_a_tool_is_described_as_dspy_reads_it_with_no_lm(peer: Peer, running: Start) -> None:
    """DSPy's own schema of a Ruby tool's arguments, and its own text for it, read as the line is."""
    running(Server(peer.channel))

    assert peer.ask({"id": 30, "kind": "describe_tool", "tool": LOOKUP}) == ToolDescribed(
        id=30,
        args={"key": {"type": "string", "default": "Paris"}},
        text="lookup, whose description is <desc>Look a key up.</desc>. "
        "It takes arguments {'key': {'type': 'string', 'default': 'Paris'}}.",
    )


def test_a_react_asks_ruby_for_each_tool_call_and_answers_once_submit_is_called(peer: Peer, running: Start) -> None:
    """DSPy's own ReAct: a tool's call reaches Ruby with the arguments DSPy parsed; submit ends it, with its history."""
    calls = [{"name": "lookup", "args": {"key": "France"}}, {"name": "submit", "args": {"answer": "Paris"}}]
    called = json.dumps({"tool_calls": calls})
    engine = Engine(answers={"next_thought": "Look it up.", "tool_calls": called})
    react: dict[str, JsonValue] = {
        "kind": "react",
        "fields": [{"name": "question", "role": "input"}, {"name": "answer", "role": "output"}],
        "tools": [LOOKUP],
    }

    running(Server(peer.channel, hosting=hosted(engine)))
    peer.send_json(call(31, predictor=react))
    asked = peer.reply()

    assert asked == ToolCall(id=1, request=31, tool="lookup", args={"key": "France"})

    peer.send_json({"id": 1, "kind": "returned", "value": "Paris, its capital"})
    reply = peer.reply()

    assert isinstance(reply, Completed)
    assert (reply.outputs["answer"], reply.outputs["termination_reason"]) == ("Paris", "submit")
    assert "Paris, its capital" in json.dumps(reply.outputs["history"])
