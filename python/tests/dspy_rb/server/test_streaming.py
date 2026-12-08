"""A streamed call: DSPy's values as lines before the reply, none once cancelled, and a provider's failure."""

from typing import Final, cast

import dspy
import pytest

from dspy_rb.server import build, standins, streaming
from dspy_rb.server.ruby import Ruby
from dspy_rb.server.serve import Server
from dspy_rb.wire.lines import RefusedError
from dspy_rb.wire.shapes import (
    Cancelled,
    Completed,
    Failed,
    Field,
    JsonValue,
    Part,
    Predictor,
    RubyProgram,
    Streamed,
    StreamListener,
    StreamResponse,
)
from tests.support.engine import Lms
from tests.support.peer import Heard, Peer, Start
from tests.support.programs import predictor
from tests.support.scripted import recorded, script

ANSWER: Final = "Your refund was sent on Monday."


def streamed(request_id: int) -> dict[str, JsonValue]:
    """Make a call streaming its answer, on the stand-in provider with the chat adapter."""
    return {
        "id": request_id,
        "kind": "call",
        "program": predictor(),
        "lm": {"model": "standin", "options": {}},
        "adapter": {"kind": "chat", "options": {}},
        "inputs": {"question": f"Where is refund {request_id}?"},
        "listeners": [{"signature_field_name": "answer"}],
    }


def served(provider: str, lms: Lms, running: Start, peer: Peer) -> None:
    """Serve the stand-in provider's chat completions, uncached."""
    lms(standin=dspy.LM("openai/gpt-4.1-mini", api_base=f"{provider}/v1", model_type="chat", cache=False))
    running(Server(peer.channel))


def heard(peer: Peer) -> list[Heard]:
    """Read Python's lines up to its reply, the reply last, the model calls among them kept by the peer."""
    read = [peer.reply()]

    while isinstance(read[-1], Streamed):
        read.append(peer.reply())

    return read


def test_each_value_is_written_in_order_before_the_reply_and_its_call_recorded(
    peer: Peer,
    provider: str,
    lms: Lms,
    running: Start,
) -> None:
    script(provider, {"fields": {"answer": ANSWER}})
    served(provider, lms, running, peer)
    peer.send_json(streamed(1))

    *before, reply = heard(peer)
    chunks = [each.value for each in before if isinstance(each, Streamed) and isinstance(each.value, StreamResponse)]
    [made] = peer.calls(1)

    assert ("".join(chunk.chunk for chunk in chunks), [chunk.is_last_chunk for chunk in chunks][-2:]) == (
        ANSWER,
        [False, True],
    )
    assert (made.outcome, made.usage is not None, reply) == (
        "completed",
        True,
        Completed(id=1, outputs={"answer": ANSWER}),
    )


def test_a_cancel_stops_the_lines_while_the_running_call_ends_recorded(
    peer: Peer,
    provider: str,
    lms: Lms,
    running: Start,
) -> None:
    script(provider, {"fields": {"answer": ANSWER}, "pause": 0.1})
    served(provider, lms, running, peer)
    peer.send_json(streamed(1))

    first = peer.reply()

    peer.send_json({"kind": "cancel", "of": 1})

    rest = heard(peer)
    [made] = peer.calls(1)

    assert (isinstance(first, Streamed), rest, len(recorded(provider))) == (True, [Cancelled(id=1)], 1)
    assert (made.outcome, made.usage is not None) == ("completed", True)


def test_a_provider_failing_mid_answer_fails_the_call_after_the_values_it_sent(
    peer: Peer,
    provider: str,
    lms: Lms,
    running: Start,
) -> None:
    script(provider, {"fields": {"answer": ANSWER}, "cut": 5})
    served(provider, lms, running, peer)
    peer.send_json(streamed(1))

    *before, reply = heard(peer)
    [made] = peer.calls(1)

    assert (len(before), made.outcome, isinstance(reply, Failed) and reply.error.ancestry[0]) == (
        2,
        "failed",
        "LMServerError",
    )


def drafting(ruby: Ruby) -> dspy.Module:
    """Make a program's stand-in holding a ChainOfThought at draft and a compiled one, which DSPy freezes, at kept."""
    fields = [Field(name="question", role="input"), Field(name="answer", role="output")]
    draft = Part(path="draft", predictor=Predictor(kind="chain_of_thought", fields=fields))
    kept = Part(path="kept", predictor=Predictor(kind="chain_of_thought", fields=fields, compiled=True))

    return build.program(RubyProgram(ruby="Drafting", parts=[draft, kept]), ruby, lms=None)


def test_a_listener_holds_the_leaf_of_the_part_its_path_names_a_frozen_ones_too_as_a_calls_part_is(ruby: Ruby) -> None:
    module = drafting(ruby)
    leaves = [cast("dspy.ChainOfThought", standins.part(module, name)).predict for name in ["draft", "kept", "draft"]]
    paths = ["draft.predict", "kept.predict", "draft.predict.lm"]
    held = [
        streaming.listener(module, StreamListener(signature_field_name="answer", predict_path=path)) for path in paths
    ]

    assert [each.predict is leaf for each, leaf in zip(held, leaves, strict=True)] == [True, True, True]


@pytest.mark.parametrize("path", ["callbacks", "nowhere"])
def test_a_listeners_path_no_part_is_at_is_refused(ruby: Ruby, path: str) -> None:
    listening = StreamListener(signature_field_name="answer", predict_path=path)

    with pytest.raises(RefusedError, match=rf"^a stream listener's predict_path {path} names no part of the program$"):
        streaming.listener(drafting(ruby), listening)
