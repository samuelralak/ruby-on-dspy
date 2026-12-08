"""Building DSPy's objects from descriptions: each kind's own keys, LMs, adapters and DummyLMs."""

import dataclasses
import logging
from typing import Any, Literal, cast, get_args, get_type_hints

import dspy
import pytest
from dspy.experimental import Noul
from dspy.lm15 import CacheConfig

from dspy_rb.server import build, conversion
from dspy_rb.server.ruby import Ruby, RubyAbort
from dspy_rb.wire.lines import RefusedError
from dspy_rb.wire.shapes import (
    LM,
    Adapter,
    CustomType,
    DummyLM,
    Field,
    NextCall,
    Part,
    Predictor,
    Raised,
    Returned,
    RubyFailure,
    RubyProgram,
    Values,
)
from tests.support.asking import REQUEST, asked
from tests.support.peer import Peer
from tests.support.programs import Nested, part

LISTED = DummyLM(answers=[{"category": "bug"}, {"category": "billing"}])

FIELDS = [
    Field(name="question", role="input", desc="the user's question"),
    Field(name="passages", role="input"),
    Field(name="answer", role="output", type="int", desc="how many passages hold it"),
]

NESTED = RubyProgram(
    ruby="Nested",
    parts=[
        part("first", "predict"),
        part("inner.answer", "chain_of_thought"),
        Part(path="again", same="first"),
        part("agent", "react"),
    ],
)


def described(kind: Literal["predict", "chain_of_thought"]) -> Predictor:
    """Describe a predictor of `kind` over FIELDS."""
    return Predictor(kind=kind, fields=FIELDS)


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
            build.predictor(stray, ruby, lms=None)


def test_decisions_are_set_on_each_kinds_leaf_as_a_copy_and_a_null_drops_one(ruby: Ruby) -> None:
    decided: Values = {"answer": {"threshold": 0.8}}
    plain = build.predictor(dataclasses.replace(described("predict"), decisions=decided), ruby, lms=None).leaf
    thinking = build.predictor(
        dataclasses.replace(described("chain_of_thought"), decisions=decided),
        ruby,
        lms=None,
    ).leaf

    assert [plain.fields, thinking.fields] == [decided, decided]
    assert plain.fields["answer"] is not decided["answer"]

    build.apply(plain, None, None, {"answer": None, "other": {"instructions": "Is it?"}})

    assert plain.fields == {"other": {"instructions": "Is it?"}}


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


def test_parts_given_one_model_object_hold_one_and_those_given_equal_ones_hold_their_own(ruby: Ruby) -> None:
    real = LM(model="openai/m", options={"cache": False})
    given: list[tuple[str, LM | DummyLM, str | None]] = [
        ("a", LISTED, None),
        ("b", LISTED, "a"),
        ("c", LISTED, None),
        ("d", real, None),
        ("e", real, "d"),
        ("f", real, None),
    ]
    parts = [
        Part(path=path, predictor=Predictor(kind="predict", fields=FIELDS, lm=lm), lm_from=at) for path, lm, at in given
    ]
    a, b, c, d, e, f = (
        leaf.lm for _, leaf in build.program(RubyProgram(ruby="Six", parts=parts), ruby, lms=None).named_predictors()
    )

    assert [a is b, a is c, d is e, d is f] == [True, False, True, False]


def test_copies_are_made_by_dspys_own_copy_in_the_order_ruby_made_them() -> None:
    built = build.lm(LM(model="openai/m", options={}, copies=[{"top_p": 0.9, "rollout_id": 1}, {"top_p": None}]))

    assert ("top_p" in built.kwargs, built.kwargs["rollout_id"]) == (False, 1)


def test_a_prompt_cache_is_dspys_own_cache_config_in_an_lm_its_copies_and_a_calls_options() -> None:
    cached = LM(model="anthropic/m", options={"prompt_cache": {"prefix": "stable"}})

    assert build.lm(cached).kwargs["prompt_cache"] == CacheConfig(prefix="stable")
    assert build.lm(dataclasses.replace(cached, copies=[{"prompt_cache": {}}])).kwargs["prompt_cache"] == CacheConfig()
    assert build.taken({"prompt_cache": {"key": "k"}, "n": 2}) == {"prompt_cache": CacheConfig(key="k"), "n": 2}


def test_an_unset_api_key_env_is_refused_given_a_table_and_never_read_for_a_program_never_called(ruby: Ruby) -> None:
    unset = LM(model="openai/gpt-4.1-mini", options={}, api_key_env="NOT_SET_ANYWHERE")
    described = Predictor(kind="predict", fields=FIELDS, lm=unset)
    unread = build.predictor(described, ruby, lms=None).leaf.lm

    assert unread is not None
    assert "api_key" not in unread.kwargs

    with pytest.raises(RefusedError, match="NOT_SET_ANYWHERE"):
        build.predictor(described, ruby, lms=build.LMTable())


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
    lm = build.dummy_lm(LISTED, ruby, REQUEST)

    assert called(lm, ruby, peer, Returned(id=1, value=1)) == ["<category>\nbilling\n</category>"]
    assert called(lm, ruby, peer, Returned(id=2, value=None)) == ["<answer>\nNo more responses\n</answer>"]


def test_a_dummy_lms_ruby_error_is_dspys_unexpected_one_and_what_ends_a_request_passes(peer: Peer, ruby: Ruby) -> None:
    lm = build.dummy_lm(LISTED, ruby, REQUEST)
    failure = RubyFailure(ruby_class="ArgumentError", message="no", fatal=False)
    failed = called(lm, ruby, peer, Raised(id=1, error=failure))
    aborted = called(lm, ruby, peer, Raised(id=2, error=dataclasses.replace(failure, fatal=True)))

    assert type(failed).__name__ == "LMUnexpectedError"
    assert isinstance(aborted, RubyAbort)
    assert str(aborted) == "ArgumentError: no"


def test_the_adapters_are_the_wires_own_kinds() -> None:
    assert set(build.ADAPTERS) == set(get_args(get_type_hints(Adapter)["kind"]))


def test_a_ruby_programs_stand_in_holds_its_parts_as_a_python_program_of_the_same_shape(ruby: Ruby) -> None:
    made = build.program(NESTED, ruby, lms=None)
    native = Nested()

    assert [name for name, _ in made.named_predictors()] == [name for name, _ in native.named_predictors()]
    assert made.dump_state() == native.dump_state()
    assert vars(made)["again"] is vars(made)["first"]


def test_a_part_the_same_as_none_before_it_is_refused_naming_its_own_path(ruby: Ruby) -> None:
    for same in ["ruby", "later", "first.signature"]:
        parts = [part("first", "predict"), Part(path="again", same=same), part("later", "predict")]

        with pytest.raises(RefusedError, match=r"^a Ruby program's again is the same as no part before it$"):
            build.program(RubyProgram(ruby="Nested", parts=parts), ruby, lms=None)


def test_each_leaf_built_carries_the_name_dspy_gives_it_into_a_copy_for_a_trace_to_name(ruby: Ruby) -> None:
    copied = build.program(NESTED, ruby, lms=None).deepcopy()
    lone = build.program(Predictor(kind="chain_of_thought", fields=FIELDS), ruby, lms=None)
    leaves = [*copied.named_predictors(), *lone.named_predictors()]

    assert [getattr(leaf, conversion.NAMED) for _, leaf in leaves] == [name for name, _ in leaves]


def test_compiled_marks_keep_a_module_or_a_chain_of_thought_frozen_but_never_a_predict(ruby: Ruby) -> None:
    parts = [
        part("inner.answer", "chain_of_thought"),
        part("thought", "chain_of_thought", compiled=True),
        part("plain", "predict", compiled=True),
    ]
    made = build.program(
        RubyProgram(ruby="Holding", parts=parts, compiled=True, compiled_modules=["inner"]),
        ruby,
        lms=None,
    )
    unmarked = build.program(RubyProgram(ruby="Holding", parts=parts), ruby, lms=None)

    assert [name for name, _ in made.named_predictors()] == ["plain"]
    assert [name for name, _ in unmarked.named_predictors()] == ["inner.answer.predict", "plain"]
    assert [made._compiled, unmarked._compiled] == [True, False]  # noqa: SLF001 - DSPy's own mark.


def test_a_part_hiding_what_its_dspy_module_holds_is_refused_without_a_warning(
    ruby: Ruby,
    caplog: pytest.LogCaptureFixture,
) -> None:
    for path, name in [("forward", "forward"), ("inner.history", "history")]:
        with pytest.raises(RefusedError, match=f"^a Ruby program's {path} would hide the {name} its DSPy module holds"):
            build.program(RubyProgram(ruby="Odd", parts=[part(path, "predict")]), ruby, lms=None)

    assert caplog.records == []


def test_a_stand_ins_copy_logs_nothing_and_keeps_a_shared_predictor_shared(
    ruby: Ruby,
    caplog: pytest.LogCaptureFixture,
) -> None:
    made = build.program(NESTED, ruby, lms=None)

    with caplog.at_level(logging.WARNING):
        copied = made.deepcopy()

    assert caplog.records == []
    assert vars(copied)["again"] is vars(copied)["first"]
    assert vars(copied)["first"] is not vars(made)["first"]


def test_a_declared_type_is_dspys_own_made_from_its_data_bound_by_name_and_none_of_its_text_parsed(ruby: Ruby) -> None:
    text = 'Say "no" -> close it'
    urgent, steps = "Decision_" + "a" * 64, "Decision_" + "b" * 64
    declared = {
        urgent: CustomType(kind="Noul", options=[[True, text], [False, "Usable"]]),
        steps: CustomType(kind="Literal", options=["escalate -> on-call", "reply"]),
    }
    fields = [
        Field(name="ticket", role="input"),
        Field(name="urgent", role="output", type=urgent, custom_types={urgent: declared[urgent]}),
        Field(name="steps", role="output", type=f"list[{steps}]", custom_types={steps: declared[steps]}),
    ]
    made = build.predictor(Predictor(kind="predict", fields=fields), ruby, lms=None).leaf.signature.fields

    assert made["urgent"].annotation is cast("Any", Noul)[(True, text), (False, "Usable")]
    assert made["steps"].annotation == list[Literal["escalate -> on-call", "reply"]]
