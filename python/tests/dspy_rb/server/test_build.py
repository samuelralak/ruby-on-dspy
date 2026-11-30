"""Building DSPy's objects from descriptions: each kind's own keys, LMs, adapters and DummyLMs."""

import dataclasses
from typing import Literal

import dspy
import pytest

from dspy_rb.server import build
from dspy_rb.server.ruby import Ruby, RubyAbort
from dspy_rb.wire.lines import RefusedError
from dspy_rb.wire.shapes import (
    LM,
    Adapter,
    DummyLM,
    Field,
    NextCall,
    Predictor,
    Raised,
    Returned,
    RubyFailure,
)
from tests.support.peer import REQUEST, Peer, asked

LISTED = DummyLM(answers=[{"category": "bug"}, {"category": "billing"}])

FIELDS = [
    Field(name="question", role="input", desc="the user's question"),
    Field(name="passages", role="input"),
    Field(name="answer", role="output", type="int", desc="how many passages hold it"),
]


def described(kind: Literal["predict", "chain_of_thought"]) -> Predictor:
    """Describe a predictor of `kind` over FIELDS."""
    return Predictor(kind=kind, fields=FIELDS)


def test_a_key_only_one_kind_takes_is_refused_on_any_other(ruby: Ruby) -> None:
    """A ReAct's tools, turns and task, and a ChainOfThought's reasoning: DSPy would build another kind without."""
    plain = described("predict")
    strays = [
        (dataclasses.replace(plain, tools=[]), "a predict takes no tools"),
        (dataclasses.replace(plain, max_iters=4), "a predict takes no max_iters"),
        (dataclasses.replace(described("chain_of_thought"), task="Answer."), "a chain_of_thought takes no task"),
        (dataclasses.replace(plain, reasoning="written"), "a predict takes no reasoning"),
        (Predictor(kind="react", fields=FIELDS, reasoning="written"), "a react takes no reasoning"),
    ]

    for stray, reason in strays:
        with pytest.raises(RefusedError, match=f"^{reason}: those are another kind's$"):
            build.predictor(stray, ruby)


def test_the_lm_table_builds_each_description_once_and_drops_the_least_recent(monkeypatch: pytest.MonkeyPatch) -> None:
    """Each description's LM is built once and kept, the least recently used dropped past the bound."""
    monkeypatch.setattr(build, "KEPT_LMS", 2)
    lms = build.LMTable()
    first, second, third = (LM(model=f"openai/m{index}", options={"cache": False}) for index in range(3))

    kept = lms.get(first)

    assert lms.get(LM(model="openai/m0", options={"cache": False})) is kept
    lms.get(second)
    lms.get(third)

    assert lms.get(first) is not kept


def test_the_lm_table_keys_an_lm_by_every_option_not_its_model_alone() -> None:
    """Two descriptions of one model with other options are two LMs, so none runs with another's options."""
    lms = build.LMTable()
    cool, warm = (LM(model="openai/m", options={"temperature": temperature}) for temperature in (0.1, 0.9))

    assert lms.get(cool) is not lms.get(warm)
    assert [lms.get(cool).kwargs["temperature"], lms.get(warm).kwargs["temperature"]] == [0.1, 0.9]


def test_a_variable_api_key_env_names_that_is_not_set_is_refused() -> None:
    """A key variable that is not set is refused, naming the variable."""
    with pytest.raises(RefusedError, match="NOT_SET_ANYWHERE"):
        build.LMTable().get(LM(model="openai/gpt-4.1-mini", options={}, api_key_env="NOT_SET_ANYWHERE"))


def test_an_adapter_is_dspys_own_with_its_options() -> None:
    """An adapter is DSPy's own class, with its options."""
    adapter = build.adapter(Adapter(kind="chat", options={"use_json_adapter_fallback": False}))

    assert isinstance(adapter, dspy.ChatAdapter)
    assert adapter.use_json_adapter_fallback is False


def called(lm: dspy.BaseLM, ruby: Ruby, peer: Peer, answer: Returned | Raised) -> object:
    """Call `lm` directly as REQUEST's code, Ruby answering its one next callback with `answer`: what it gave."""
    callback, outcome = asked(ruby, peer, lambda: lm("Hi"), answer)

    assert callback == NextCall(id=callback.id, request=REQUEST)

    return outcome


def test_a_dummy_lms_list_asks_ruby_for_each_answer_none_left_giving_dspys_default(peer: Peer, ruby: Ruby) -> None:
    """Each call formats the answer at the index Ruby gives, as DSPy does; with none left, DSPy's own default answer."""
    lm = build.dummy_lm(LISTED, ruby)

    assert called(lm, ruby, peer, Returned(id=1, value=1)) == ["<category>\nbilling\n</category>"]
    assert called(lm, ruby, peer, Returned(id=2, value=None)) == ["<answer>\nNo more responses\n</answer>"]


def test_a_dummy_lms_ruby_error_is_dspys_unexpected_one_and_what_ends_a_request_passes(peer: Peer, ruby: Ruby) -> None:
    """Ruby's error in a next callback is an engine's to DSPy, asked once; what ends its request escapes untouched."""
    lm = build.dummy_lm(LISTED, ruby)
    failure = RubyFailure(ruby_class="ArgumentError", message="no", fatal=False)
    failed = called(lm, ruby, peer, Raised(id=1, error=failure))
    aborted = called(lm, ruby, peer, Raised(id=2, error=dataclasses.replace(failure, fatal=True)))

    assert type(failed).__name__ == "LMUnexpectedError"
    assert isinstance(aborted, RubyAbort)
    assert str(aborted) == "ArgumentError: no"
