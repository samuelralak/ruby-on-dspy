"""What DSPy tells Ruby, checked on its own: scrubbing, failures, the raw instruction, each call's facts."""

import base64
import contextlib
import threading
import uuid
from collections.abc import Callable
from typing import Any, cast

import dspy
import pytest
from dspy.clients import base_lm
from dspy.lm15 import RateLimitError

from dspy_rb.server import build, facts
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire import lines
from dspy_rb.wire.shapes import CUT_AT, KEY_LIKE, Call, Completed, Field, Predictor, Progress
from tests.support.bounds import WAIT, wait_until
from tests.support.engine import Engine, lm
from tests.support.peer import Peer
from tests.support.recording import recorder, replied, serving
from tests.support.scripted import script


def test_scrub_keeps_the_first_line_cut_where_a_key_may_start_and_short() -> None:
    assert facts.scrub("bad request\ntraceback") == "bad request"
    assert facts.scrub("refused, x-api-key: sk-0123456789abcdef") == "refused, [cut]"
    assert facts.scrub("token AIza0123456789abcdef0123456789") == "token [redacted]"
    assert len(facts.scrub("a " * 1000)) == facts.MESSAGE_LIMIT


def test_scrub_shows_base64_by_its_length_alone() -> None:
    payload = base64.b64encode(bytes(range(256)) * 4).decode()

    assert facts.scrub(f"Unrecognized image string: {payload}. Load it.") == (
        f"Unrecognized image string: <base64 ({len(payload)} chars)>. Load it."
    )


def test_a_failure_gives_the_class_then_its_bases_and_dspys_retryable_verdict() -> None:
    rate_limited = facts.failure(RateLimitError("slow down", provider="standin"))
    plain = facts.failure(ValueError("no"))

    assert rate_limited.ancestry == ["RateLimitError", "ProviderError", "LM15Error", "Exception", "BaseException"]
    assert (plain.ancestry, plain.message, plain.retryable) == (
        ["ValueError", "Exception", "BaseException"],
        "no",
        False,
    )


def test_the_instruction_is_the_raw_text_the_leaf_holds(ruby: Ruby) -> None:
    fields = [Field(name="q", role="input"), Field(name="a", role="output")]
    built = build.predictor(
        Predictor(kind="chain_of_thought", fields=fields, instructions="Be brief.\n"),
        ruby,
        lms=None,
    )

    assert facts.instruction(built.leaf) == "Be brief.\n"


def test_the_key_rules_are_rubys_own_carried_in_the_wire() -> None:
    assert (facts.KEYS.pattern, facts.SECRET_START.pattern) == (KEY_LIKE, CUT_AT)
    assert facts.scrub("bad key AIzaSyD0123456789abcdefghijklmnopqrstu here") == "bad key [redacted] here"


ADVICE = [
    "Your default credentials were not found. To set up Application Default Credentials, "
    "see https://cloud.google.com/docs/authentication/external/set-up-adc for more information.",
    "Unable to locate credentials",
    "The AWS Access Key Id you provided does not exist in our records.",
]


def test_a_providers_sign_in_advice_survives_while_a_key_is_cut_or_hidden() -> None:
    openai = "Incorrect API key provided: sk-proj-abcd. You can find your API key at https://platform.openai.com."

    assert [facts.scrub(each) for each in ADVICE] == ADVICE
    assert facts.scrub(openai) == "Incorrect [cut]"
    assert facts.scrub("Invalid header Authorization: Bearer abc") == "Invalid header [cut]"
    assert [facts.scrub(f"{each} sk-live-0123456789") for each in ADVICE] == [f"{each} [redacted]" for each in ADVICE]


def test_a_call_still_running_as_the_reply_is_written_is_counted_running_and_follows_it(peer: Peer) -> None:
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


def test_a_call_whose_facts_fail_after_the_reply_still_writes_a_line_ruby_counts(
    peer: Peer,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    gate = threading.Event()
    engine = Engine(gate=gate, raw="ok")
    recorded = recorder(peer, 4)

    def moved(*_: object) -> None:
        message = "an internal DSPy moved"

        raise KeyError(message)

    def answer() -> None:
        with serving(recorded):
            lm(engine)("Still running at the reply?")

    monkeypatch.setattr(facts, "_settings", moved)
    asking = threading.Thread(target=answer, daemon=True)

    asking.start()
    wait_until(lambda: engine.requests)

    counts = replied(recorded)

    gate.set()
    asking.join(WAIT)

    assert (counts, peer.line()) == ((0, 1), Progress(id=4))


def test_a_direct_call_is_read_from_its_prepared_request_and_result_with_no_predictor(peer: Peer) -> None:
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
    assert (made.settings.temperature, made.usage is not None, made.adaptations) == (0.5, True, None)


@pytest.mark.parametrize(
    ("model", "options", "shown"),
    [
        ("anthropic/claude-opus-5-5", {"reasoning_effort": "none"}, ("off", ("dropped", "defaulted"))),
        (
            "anthropic/claude-sonnet-5-5",
            {"reasoning_effort": "low", "temperature": 0.5},
            ("low", ("dropped", "defaulted")),
        ),
    ],
)
def test_a_calls_settings_show_the_effort_asked_and_its_adaptations_what_went_out_otherwise(
    peer: Peer,
    provider: str,
    model: str,
    options: dict[str, object],
    shown: tuple[str, tuple[str, ...]],
) -> None:
    script(provider)

    with serving(recorder(peer, 13)):
        dspy.LM(model, api_base=provider, cache=False, num_retries=0, **options)("Capital of Kenya?")

    made = peer.made()

    assert (made.settings.reasoning_effort, tuple(each.action for each in made.adaptations or [])) == shown


def test_a_direct_call_that_fails_is_recorded_with_the_messages_it_sent(peer: Peer) -> None:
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


def test_a_tools_calls_and_results_are_recorded_by_name_args_and_text_each_on_a_line(
    peer: Peer,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    recorded = recorder(peer, 12)
    called = {"type": "tool_call", "id": "call_0", "name": "lookup", "input": {"key": "Rome"}}
    result = {"type": "tool_result", "id": "call_0", "content": [{"type": "text", "text": "Sunny in Rome"}]}
    shown = '{"name": "lookup", "args": {"key": "Rome"}}'

    # A tool's call and result as DSPy's history_messages writes them (dspy/_vendor/lm15/serde.py:201-212).
    sent: list[dict[str, object]] = [
        {"role": "assistant", "content": [{"type": "text", "text": "Looking."}, called, called]},
        {"role": "tool", "content": [result, result]},
    ]

    def written(_: object) -> list[dict[str, object]]:
        return sent

    monkeypatch.setattr(facts, "history_messages", written)

    with serving(recorded):
        lm(Engine(raw="Sunny."))("Weather?")

    assert [message.text for message in peer.made().messages] == [
        f"Looking.\n{shown}\n{shown}",
        "Sunny in Rome\nSunny in Rome",
        "Sunny.",
    ]


def test_a_data_part_is_recorded_as_its_value_in_json_as_a_decision_request_sends_jev_its_state(
    peer: Peer,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    state = {"inputs": {"ticket": "Le café est fermé"}, "demos": [{"urgent": False}]}

    # A decision request's state as DSPy's history_messages writes it (dspy/_vendor/lm15/serde.py:214-215).
    def written(_: object) -> list[dict[str, object]]:
        return [{"role": "user", "content": [{"type": "data", "value": state}]}]

    monkeypatch.setattr(facts, "history_messages", written)

    with serving(recorder(peer, 14)):
        lm(Engine(raw="{}"))("Urgent?")

    assert peer.made().messages[0].text == '{"inputs": {"ticket": "Le café est fermé"}, "demos": [{"urgent": false}]}'


def test_each_call_carries_an_id_of_its_own_a_random_uuid(peer: Peer) -> None:
    recorded = recorder(peer, 11)
    model = lm(Engine(raw="Paris."))

    with serving(recorded):
        model("What is the capital of France?")
        model("What is the capital of France?")

    ids = [peer.made().id, peer.made().id]

    assert [uuid.UUID(each).version for each in ids] == [4, 4]
    assert ids[0] != ids[1]


def test_a_calls_facts_are_recorded_with_dspys_history_off(peer: Peer) -> None:
    recorded = recorder(peer, 10)

    with serving(recorded), dspy.context(disable_history=True):
        lm(Engine(raw="Paris."))("What is the capital of France?")

    assert ([message.text for message in peer.made().messages], replied(recorded)) == (
        ["What is the capital of France?", "Paris."],
        (0, 0),
    )


def parity(case: str) -> Callable[[], object]:
    """Make the call of `case`, on a stand-in that answers in the chat format, as DSPy would."""
    engine = Engine(answers={"answer": "Paris"}, cost=0.0025)
    failing = Engine(error=RateLimitError("slow down", provider="standin"))

    return {
        "a Predict": lambda: dspy.Predict("question -> answer")(question="Capital?", lm=lm(engine)),
        "a ChainOfThought": lambda: dspy.ChainOfThought("question -> answer")(question="Capital?", lm=lm(engine)),
        "a direct call of a string": lambda: lm(engine)("hi", temperature=0.3, max_tokens=50),
        "n=2": lambda: lm(engine)("hi", n=2),
        "a failed Predict": lambda: dspy.Predict("q -> a")(q="x", lm=lm(failing)),
    }[case]


@pytest.mark.parametrize(
    "case",
    [
        "a Predict",
        "a ChainOfThought",
        "a direct call of a string",
        "n=2",
        "a failed Predict",
    ],
)
def test_a_calls_facts_are_those_dspy_writes_its_own_history_entry_from(peer: Peer, case: str) -> None:
    recorded = recorder(peer, 9)

    with serving(recorded), dspy.context(adapter=dspy.ChatAdapter()), contextlib.suppress(Exception):
        parity(case)()

    made = peer.made()
    entry = cast("dict[str, Any]", base_lm.GLOBAL_HISTORY[-1]) if case != "a failed Predict" else None

    assert [message.text for message in made.messages[: len(sent(made))]] == sent(made)

    if entry is None:
        assert (made.outcome, made.usage, made.cost) == ("failed", None, None)
        assert [message.role for message in made.messages] == ["system", "user"]
        return

    outputs = [output if isinstance(output, str) else output["text"] for output in entry["outputs"]]

    assert [message.text for message in made.messages if message.role == "assistant"] == outputs
    assert [record["role"] for record in entry["messages"]] == [
        message.role for message in made.messages if message.role != "assistant"
    ]
    assert made.usage is not None
    assert (made.usage.prompt_tokens, made.usage.completion_tokens) == (
        entry["usage"]["prompt_tokens"],
        entry["usage"]["completion_tokens"],
    )
    assert (made.model, made.response_model, made.cost, made.cost_details) == (
        entry["model"],
        entry["response_model"],
        entry["cost"],
        entry.get("cost_details"),
    )
    assert (made.settings.temperature, made.settings.max_tokens) == (
        entry["request"].config.temperature,
        entry["request"].config.max_tokens,
    )


def sent(made: Call) -> list[str]:
    """Give the texts of the messages a call sent, before what came back."""
    return [message.text for message in made.messages if message.role != "assistant"]
