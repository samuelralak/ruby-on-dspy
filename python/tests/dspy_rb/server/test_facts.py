"""What DSPy tells Ruby, checked on its own: scrubbing, stops, failures, the raw instruction, each call's facts."""

import threading

import dspy
import pytest
from dspy.lm15 import RateLimitError

from dspy_rb.server import build, facts
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire import lines
from dspy_rb.wire.shapes import KEY_LIKE, Completed, Field, Predictor, Progress
from tests.support.bounds import WAIT, wait_until
from tests.support.engine import Engine, lm
from tests.support.peer import Peer
from tests.support.recording import recorder, replied, serving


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


def test_the_key_rule_is_rubys_own_carried_in_the_wire() -> None:
    """Python redacts by the one rule Ruby's Secrets declares, read from the generated definition."""
    assert facts.KEYS.pattern == KEY_LIKE
    assert facts.scrub("bad key AIzaSyD0123456789abcdefghijklmnopqrstu here") == "bad key [redacted] here"


def test_a_call_still_running_as_the_reply_is_written_is_counted_running_and_follows_it(peer: Peer) -> None:
    """The counts hold still while the reply is written: a call that ends after it is in `running`, and comes next."""
    gate = threading.Event()
    engine = Engine(gate=gate)
    recorded = recorder(peer, 3)

    def answer() -> None:
        with serving(recorded), dspy.context(lm=lm(engine), adapter=dspy.ChatAdapter()):
            dspy.Predict("question -> answer")(question="?")

    asking = threading.Thread(target=answer, daemon=True)

    asking.start()

    wait_until(lambda: engine.requests)

    with recorded.settled() as counts:
        peer.channel.write(lines.line_or_raise(Completed(id=3, outputs={}, running=counts[1])))

    gate.set()
    asking.join(WAIT)

    assert counts == (0, 1)
    assert [type(peer.line()), type(peer.line())] == [Completed, Progress]


def test_a_direct_call_is_read_from_its_prepared_request_and_result_with_no_predictor(peer: Peer) -> None:
    """With no Predict on its path, a call's facts are its prepared request's and result's, and no component."""
    recorded = recorder(peer, 7)
    model = lm(Engine(raw="Paris.", cost=0.0025))

    with serving(recorded):
        outputs = model("What is the capital of France?", temperature=0.5)

    made = peer.made()

    assert outputs == ["Paris."]

    assert (made.component, made.instruction, made.cost, made.outcome) == (None, None, 0.0025, "completed")
    assert [(message.role, message.text) for message in made.messages] == [
        ("user", "What is the capital of France?"),
        ("assistant", "Paris."),
    ]
    assert (made.settings.temperature, made.usage is not None) == (0.5, True)


def test_a_direct_call_that_fails_is_recorded_with_the_messages_it_sent(peer: Peer) -> None:
    """A failed direct call is recorded, not counted unrecorded, with its prepared request's messages."""
    recorded = recorder(peer, 8)
    model = lm(Engine(error=RateLimitError("slow down", provider="standin")))

    with serving(recorded), pytest.raises(Exception, match="slow down"):
        model("What is the capital of France?")

    made = peer.made()

    assert (made.outcome, made.instruction) == ("failed", None)
    assert [(message.role, message.text) for message in made.messages] == [
        ("user", "What is the capital of France?"),
    ]
    assert replied(recorded) == (0, 0)
