"""What DSPy tells Ruby, checked on its own: scrubbing, outputs, stops, failures and the raw instruction."""

import dspy
import pytest
from dspy.lm15 import RateLimitError

from dspy_rb.server import build, facts
from dspy_rb.wire.shapes import Field, Predictor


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


def test_outputs_give_each_field_as_json_and_a_reasoning_as_its_text() -> None:
    """Outputs come as JSON values, a Reasoning as its text."""
    prediction = dspy.Prediction(answer="Paris", reasoning=dspy.Reasoning(content="It is the capital."), score=0.9)

    assert facts.outputs(prediction) == {"answer": "Paris", "reasoning": "It is the capital.", "score": 0.9}


def test_an_output_json_cannot_carry_fails_naming_its_field() -> None:
    """An output JSON cannot carry raises, naming the field."""
    with pytest.raises(ValueError, match="output score cannot be written as JSON"):
        facts.outputs(dspy.Prediction(score=float("nan")))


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


def test_the_instruction_is_the_raw_text_the_leaf_holds() -> None:
    """The raw instruction is the leaf's text, byte for byte."""
    fields = [Field(name="q", role="input"), Field(name="a", role="output")]
    built = build.predictor(Predictor(kind="chain_of_thought", fields=fields, instructions="Be brief.\n"))

    assert facts.instruction(built.leaf) == "Be brief.\n"


def test_the_defaults_are_dspys_and_each_engines_own() -> None:
    """Welcome's defaults are DSPy's retries and each engine's own timeout."""
    defaults = facts.defaults()

    assert (defaults.num_retries, defaults.lm15_timeout, defaults.litellm_timeout) == (3, 600.0, 600.0)
