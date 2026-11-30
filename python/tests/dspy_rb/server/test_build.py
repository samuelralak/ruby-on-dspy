"""Building DSPy's objects from descriptions: each kind's own keys, LMs, adapters and DummyLMs."""

import dataclasses
import logging
from typing import Literal, get_args, get_type_hints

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
    Part,
    Predictor,
    Raised,
    Returned,
    RubyFailure,
    RubyProgram,
)
from tests.support.asking import REQUEST, asked
from tests.support.peer import Peer

LISTED = DummyLM(answers=[{"category": "bug"}, {"category": "billing"}])

FIELDS = [
    Field(name="question", role="input", desc="the user's question"),
    Field(name="passages", role="input"),
    Field(name="answer", role="output", type="int", desc="how many passages hold it"),
]


QA = [Field(name="question", role="input"), Field(name="answer", role="output")]


def described(kind: Literal["predict", "chain_of_thought"]) -> Predictor:
    """Describe a predictor of `kind` over FIELDS."""
    return Predictor(kind=kind, fields=FIELDS)


def part(
    path: str,
    kind: Literal["predict", "chain_of_thought", "react"] = "predict",
    *,
    compiled: bool = False,
) -> Part:
    """Describe a part at `path`: a predictor of `kind` over QA, marked compiled if said."""
    return Part(path=path, predictor=Predictor(kind=kind, fields=QA, compiled=compiled or None))


class _Inner(dspy.Module):
    def __init__(self) -> None:
        super().__init__()
        self.answer = dspy.ChainOfThought("question -> answer")


class _Nested(dspy.Module):
    """Ruby's Nested as a Python user writes it, with a ReAct beside it."""

    def __init__(self) -> None:
        super().__init__()
        self.first = dspy.Predict("question -> answer")
        self.inner = _Inner()
        self.again = self.first
        self.agent = dspy.ReAct("question -> answer", tools=[])


NESTED = RubyProgram(
    ruby="Nested",
    parts=[
        part("first"),
        part("inner.answer", "chain_of_thought"),
        Part(path="again", same="first"),
        part("agent", "react"),
    ],
)


def test_a_key_only_one_kind_takes_is_refused_on_any_other(ruby: Ruby) -> None:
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
    monkeypatch.setattr(build, "KEPT_LMS", 2)
    lms = build.LMTable()
    first, second, third = (LM(model=f"openai/m{index}", options={"cache": False}) for index in range(3))

    kept = lms.get(first)

    assert lms.get(LM(model="openai/m0", options={"cache": False})) is kept
    lms.get(second)
    lms.get(third)

    assert lms.get(first) is not kept


def test_the_lm_table_keys_an_lm_by_every_option_not_its_model_alone() -> None:
    lms = build.LMTable()
    cool, warm = (LM(model="openai/m", options={"temperature": temperature}) for temperature in (0.1, 0.9))

    assert lms.get(cool) is not lms.get(warm)
    assert [lms.get(cool).kwargs["temperature"], lms.get(warm).kwargs["temperature"]] == [0.1, 0.9]


def test_a_variable_api_key_env_names_that_is_not_set_is_refused() -> None:
    with pytest.raises(RefusedError, match="NOT_SET_ANYWHERE"):
        build.LMTable().get(LM(model="openai/gpt-4.1-mini", options={}, api_key_env="NOT_SET_ANYWHERE"))


def test_an_adapter_is_dspys_own_with_its_options() -> None:
    adapter = build.adapter(Adapter(kind="chat", options={"use_json_adapter_fallback": False}))

    assert isinstance(adapter, dspy.ChatAdapter)
    assert adapter.use_json_adapter_fallback is False


def called(lm: dspy.BaseLM, ruby: Ruby, peer: Peer, answer: Returned | Raised) -> object:
    """Call `lm` directly as REQUEST's code, Ruby answering its one next callback with `answer`: what it gave."""
    callback, outcome = asked(ruby, peer, lambda: lm("Hi"), answer)

    assert callback == NextCall(id=callback.id, request=REQUEST)

    return outcome


def test_a_dummy_lms_list_asks_ruby_for_each_answer_none_left_giving_dspys_default(peer: Peer, ruby: Ruby) -> None:
    lm = build.dummy_lm(LISTED, ruby)

    assert called(lm, ruby, peer, Returned(id=1, value=1)) == ["<category>\nbilling\n</category>"]
    assert called(lm, ruby, peer, Returned(id=2, value=None)) == ["<answer>\nNo more responses\n</answer>"]


def test_a_dummy_lms_ruby_error_is_dspys_unexpected_one_and_what_ends_a_request_passes(peer: Peer, ruby: Ruby) -> None:
    lm = build.dummy_lm(LISTED, ruby)
    failure = RubyFailure(ruby_class="ArgumentError", message="no", fatal=False)
    failed = called(lm, ruby, peer, Raised(id=1, error=failure))
    aborted = called(lm, ruby, peer, Raised(id=2, error=dataclasses.replace(failure, fatal=True)))

    assert type(failed).__name__ == "LMUnexpectedError"
    assert isinstance(aborted, RubyAbort)
    assert str(aborted) == "ArgumentError: no"


def test_the_adapters_are_the_wires_own_kinds() -> None:
    assert set(build.ADAPTERS) == set(get_args(get_type_hints(Adapter)["kind"]))


def test_a_ruby_programs_stand_in_holds_its_parts_as_a_python_program_of_the_same_shape(ruby: Ruby) -> None:
    made = build.program(NESTED, ruby)
    native = _Nested()

    assert [name for name, _ in made.named_predictors()] == ["first", "inner.answer.predict", "agent.react"]
    assert [name for name, _ in made.named_predictors()] == [name for name, _ in native.named_predictors()]
    assert made.dump_state() == native.dump_state()
    assert vars(made)["again"] is vars(made)["first"]


def test_compiled_marks_keep_a_module_or_a_chain_of_thought_frozen_but_never_a_predict(ruby: Ruby) -> None:
    parts = [
        part("inner.answer", "chain_of_thought"),
        part("thought", "chain_of_thought", compiled=True),
        part("plain", compiled=True),
    ]
    made = build.program(RubyProgram(ruby="Holding", parts=parts, compiled=True, compiled_modules=["inner"]), ruby)
    unmarked = build.program(RubyProgram(ruby="Holding", parts=parts), ruby)

    assert [name for name, _ in made.named_predictors()] == ["plain"]
    assert [name for name, _ in unmarked.named_predictors()] == ["inner.answer.predict", "plain"]
    assert [made._compiled, unmarked._compiled] == [True, False]  # noqa: SLF001 - DSPy's own mark.


def test_a_part_hiding_what_dspys_module_holds_or_giving_both_forms_or_neither_is_refused(ruby: Ruby) -> None:
    both = Part(path="answer", predictor=Predictor(kind="predict", fields=QA), same="first")
    refusals = [
        ([part("forward")], "a Ruby program's forward would hide DSPy's own forward: name the variable otherwise"),
        ([part("inner.history")], "a Ruby program's inner.history would hide DSPy's own history: name the"),
        ([part("first"), both], "the part at answer gives both a predictor and the path it shares, or neither"),
        ([Part(path="answer")], "the part at answer gives both a predictor and the path it shares, or neither"),
    ]

    for parts, reason in refusals:
        with pytest.raises(RefusedError, match=f"^{reason}"):
            build.program(RubyProgram(ruby="Odd", parts=parts), ruby)


def test_a_stand_ins_copy_logs_nothing_asks_the_same_ruby_and_keeps_a_shared_predictor_shared(
    ruby: Ruby,
    caplog: pytest.LogCaptureFixture,
) -> None:
    made = build.program(NESTED, ruby)

    with caplog.at_level(logging.WARNING):
        copied = made.deepcopy()

    assert caplog.records == []
    assert vars(copied)["ruby"] is ruby
    assert vars(copied)["again"] is vars(copied)["first"]
    assert vars(copied)["first"] is not vars(made)["first"]
