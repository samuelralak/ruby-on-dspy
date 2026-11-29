"""What DSPy tells Ruby, checked on its own: scrubbing, stops, failures, the raw instruction, the recorder."""

import threading
import time
from dataclasses import dataclass, field

import dspy
import pytest
from dspy.lm15 import RateLimitError, Request, Response

from dspy_rb.server import build, facts, traffic
from dspy_rb.server.gate import Gate
from dspy_rb.server.ruby import Ruby
from dspy_rb.server.traffic import Exchange
from dspy_rb.wire import lines
from dspy_rb.wire.shapes import KEY_LIKE, Completed, Field, Predictor, Progress
from tests.support import WAIT, Engine, Peer, lm, wait_until

CALLS = 6
PERMITS = 2


class Stop(BaseException):
    """A host's stop, with public and private attributes."""

    def __init__(self) -> None:
        """Carry a code, a reason holding a key, something JSON cannot carry, and a private value."""
        super().__init__("stopped")
        self.code = 75
        self.reason = "the cap; Authorization: Bearer sk-live-0123456789abcdef"
        self.ledger = object()
        self._private = "kept back"


def test_scrub_keeps_the_first_line_cut_where_a_key_may_start_and_short() -> None:
    """A message keeps only its first line, cut where a header or key may start, redacted, and short."""
    assert facts.scrub("bad request\ntraceback") == "bad request"
    assert facts.scrub("refused, x-api-key: sk-0123456789abcdef") == "refused, [cut]"
    assert facts.scrub("token AIza0123456789abcdef0123456789") == "token [redacted]"
    assert len(facts.scrub("a " * 1000)) == facts.MESSAGE_LIMIT


def test_a_stop_gives_its_class_and_its_public_attributes_json_can_carry_scrubbed() -> None:
    """A stop keeps its class and public JSON-safe attributes, strings scrubbed, the rest left out."""
    stop = facts.stop(Stop())

    assert stop.python_class == "Stop"
    assert stop.attributes == {"code": 75, "reason": "the cap; [cut]"}


def test_a_failure_gives_the_class_then_its_bases_and_dspys_retryable_verdict() -> None:
    """A failure names its class then its bases, and whether DSPy counts it retryable."""
    rate_limited = facts.failure(RateLimitError("slow down", provider="standin"))
    plain = facts.failure(ValueError("no"))

    assert rate_limited.ancestry == ["RateLimitError", "ProviderError", "LM15Error", "Exception", "BaseException"]
    assert (plain.ancestry, plain.message, plain.retryable) == (
        ["ValueError", "Exception", "BaseException"],
        "no",
        False,
    )


def test_the_instruction_is_the_raw_text_the_leaf_holds(ruby: Ruby) -> None:
    """The raw instruction is the leaf's text, byte for byte."""
    fields = [Field(name="q", role="input"), Field(name="a", role="output")]
    built = build.predictor(Predictor(kind="chain_of_thought", fields=fields, instructions="Be brief.\n"), ruby)

    assert facts.instruction(built.leaf) == "Be brief.\n"


def test_the_defaults_are_dspys_and_each_engines_own() -> None:
    """Welcome's defaults are DSPy's retries and each engine's own timeout."""
    defaults = facts.defaults()

    assert (defaults.num_retries, defaults.lm15_timeout, defaults.litellm_timeout) == (3, 600.0, 600.0)


@dataclass
class Counting(Engine):
    """An engine that notes the most calls it was answering at once."""

    most: int = 0
    _now: int = 0
    _lock: threading.Lock = field(default_factory=threading.Lock)

    def complete(self, request: Request) -> Response:
        """Answer after a pause, counting the calls in hand meanwhile."""
        with self._lock:
            self._now += 1
            self.most = max(self.most, self._now)

        try:
            time.sleep(0.05)

            return super().complete(request)
        finally:
            with self._lock:
                self._now -= 1


def answer(engine: Engine, recorder: facts.Recorder) -> None:
    """Ask one question on `engine`, recorded by `recorder`."""
    with dspy.context(lm=lm(engine), adapter=dspy.ChatAdapter(), callbacks=[recorder]):
        dspy.Predict("question -> answer")(question="?")


def test_the_key_rule_is_rubys_own_carried_in_the_wire() -> None:
    """Python redacts by the one rule Ruby's Secrets declares, read from the generated definition."""
    assert facts.KEYS.pattern == KEY_LIKE
    assert facts.scrub("bad key AIzaSyD0123456789abcdefghijklmnopqrstu here") == "bad key [redacted] here"


def test_a_call_still_running_as_the_reply_is_written_is_counted_running_and_follows_it(peer: Peer) -> None:
    """The counts hold still while the reply is written: a call that ends after it is in `running`, and comes next."""
    gate = threading.Event()
    engine = Engine(gate=gate)
    recorder = facts.Recorder(peer.channel, Exchange(3))
    asking = threading.Thread(target=answer, args=(engine, recorder), daemon=True)

    asking.start()

    wait_until(lambda: engine.requests)

    with recorder.settled() as counts:
        peer.channel.write(lines.line_or_raise(Completed(id=3, outputs={}, running=counts[1])))

    gate.set()
    asking.join(5)

    assert counts == (0, 1)
    assert [type(peer.line()), type(peer.line())] == [Completed, Progress]


def test_a_direct_call_is_read_from_its_lms_own_history_with_no_predictor(peer: Peer) -> None:
    """With no Predict on its path, a call's facts are its LM's own history entry's: no component, no instruction."""
    recorder = facts.Recorder(peer.channel, Exchange(7))
    model = lm(Engine(raw="Paris.", cost=0.0025))

    with dspy.context(callbacks=[recorder]):
        outputs = model("What is the capital of France?", temperature=0.5)

    progress = peer.line()

    assert outputs == ["Paris."]
    assert isinstance(progress, Progress)
    made = progress.call

    assert (made.component, made.instruction, made.cost, made.outcome) == (None, None, 0.0025, "completed")
    assert [(message.role, message.text) for message in made.messages] == [
        ("user", "What is the capital of France?"),
        ("assistant", "Paris."),
    ]
    assert (made.settings.temperature, made.usage is not None) == (0.5, True)


def test_a_direct_call_that_fails_is_recorded_though_its_request_is_never_read(peer: Peer) -> None:
    """A failed direct call is recorded, not counted unrecorded: DSPy builds its request after the call starts."""
    recorder = facts.Recorder(peer.channel, Exchange(8))
    model = lm(Engine(error=RateLimitError("slow down", provider="standin")))

    with dspy.context(callbacks=[recorder]), pytest.raises(Exception, match="slow down"):
        model("What is the capital of France?")

    progress = peer.line()

    assert isinstance(progress, Progress)
    assert (progress.call.outcome, progress.call.messages, progress.call.instruction) == ("failed", [], None)

    with recorder.settled() as counts:
        assert counts == (0, 0)


def gated(engine: Engine, recorder: facts.Recorder) -> None:
    """Ask one question on `engine` as `recorder`'s request, its gate first and the recorder last."""
    callbacks = [recorder.gate, recorder]

    with dspy.context(
        lm=lm(engine),
        adapter=dspy.ChatAdapter(),
        callbacks=callbacks,
        **{traffic.KEY: recorder.exchange},
    ):
        dspy.Predict("question -> answer")(question="?")


def test_permits_keep_the_model_calls_in_flight_to_their_number_and_all_come_back(peer: Peer) -> None:
    """In attach mode a model call holds a permit from its start to its end, so no more run at once than there are."""
    gate = Gate(permits=threading.Semaphore(PERMITS), deadline=WAIT)
    engine = Counting()
    asking = [
        threading.Thread(target=gated, args=(engine, facts.Recorder(peer.channel, Exchange(n), gate=gate)), daemon=True)
        for n in range(1, CALLS + 1)
    ]

    for thread in asking:
        thread.start()

    ends = time.monotonic() + WAIT

    for thread in asking:
        thread.join(max(0, ends - time.monotonic()))

    assert (len(engine.requests), engine.most) == (CALLS, PERMITS)
    assert gate.permits is not None
    assert [gate.permits.acquire(blocking=False) for _ in range(PERMITS + 1)] == [True] * PERMITS + [False]
    assert sorted(each.id for each in (peer.line() for _ in range(CALLS)) if isinstance(each, Progress)) == list(
        range(1, CALLS + 1),
    )
