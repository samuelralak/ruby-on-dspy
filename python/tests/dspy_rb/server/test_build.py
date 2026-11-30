"""Building DSPy's objects from descriptions: raw instructions on every kind, demos, fields, LMs, adapters."""

import dataclasses

import dspy
import pytest
from dspy.utils import dummies

from dspy_rb.server import build, facts
from dspy_rb.server.ruby import Ruby, RubyAbort
from dspy_rb.wire.lines import RefusedError
from dspy_rb.wire.shapes import (
    LM,
    Adapter,
    DummyLM,
    Example,
    Field,
    NextCall,
    Predictor,
    Raised,
    Returned,
    RubyFailure,
    Tool,
    ToolArg,
    Values,
)
from tests.support.peer import REQUEST, Peer, asked

LISTED = DummyLM(answers=[{"category": "bug"}, {"category": "billing"}])

# Texts inspect.cleandoc reshapes: only applying them last keeps them raw.
RESHAPED = [
    "Answer from the passages.\n",
    "Answer from the passages.\n  - be brief\n  - say when they do not hold it",
    "Answer from the passages.\n\t- be brief",
]
KINDS = [
    ("predict", None),
    ("chain_of_thought", "written"),
    ("chain_of_thought", None),
]
TEMPERATURE = 0.5
FIELDS = [
    Field(name="question", role="input", desc="the user's question"),
    Field(name="passages", role="input"),
    Field(name="answer", role="output", type="int", desc="how many passages hold it"),
]


def described(kind: str, reasoning: str | None, instructions: str | None = None) -> Predictor:
    """Describe a predictor of `kind` over FIELDS."""
    return Predictor(
        kind="predict" if kind == "predict" else "chain_of_thought",
        fields=FIELDS,
        reasoning="written" if reasoning == "written" else None,
        instructions=instructions,
    )


@pytest.mark.parametrize(("kind", "reasoning"), KINDS)
@pytest.mark.parametrize("text", RESHAPED)
def test_instructions_are_held_raw_on_every_kind(kind: str, reasoning: str | None, text: str, ruby: Ruby) -> None:
    """Each reshaped text is held byte for byte, on every predictor kind."""
    built = build.predictor(described(kind, reasoning, text), ruby)

    assert facts.instruction(built.leaf) == text


@pytest.mark.parametrize(("kind", "reasoning"), KINDS)
def test_demos_are_set_on_the_leaf_in_order_with_their_input_keys(kind: str, reasoning: str | None, ruby: Ruby) -> None:
    """Demos become DSPy's Examples on the leaf, in order, each with its input keys only when given."""
    demos = [
        Example(record={"question": "Capital of Peru?", "answer": "Lima"}, input_keys=["question"]),
        Example(record={"answer": "Rome", "dspy_split": "train"}),
    ]
    built = build.predictor(dataclasses.replace(described(kind, reasoning), demos=demos), ruby)

    assert built.leaf.demos == [
        dspy.Example(question="Capital of Peru?", answer="Lima"),
        dspy.Example(answer="Rome", dspy_split="train"),
    ]
    assert built.leaf.demos[0].inputs().keys() == ["question"]
    assert build.predictor(described(kind, reasoning), ruby).leaf.demos == []


@pytest.mark.parametrize(("kind", "reasoning"), KINDS)
def test_no_instructions_leave_dspys_default(kind: str, reasoning: str | None, ruby: Ruby) -> None:
    """No instructions leave DSPy's own default."""
    built = build.predictor(described(kind, reasoning), ruby)

    assert facts.instruction(built.leaf) == "Given the fields `question`, `passages`, produce the fields `answer`."


def test_fields_keep_their_order_type_and_description_only_when_given(ruby: Ruby) -> None:
    """Fields keep their order and type, and a description only when one was given."""
    signature = build.predictor(described("predict", None), ruby).leaf.signature

    assert list(signature.fields) == ["question", "passages", "answer"]
    assert signature.fields["answer"].annotation is int

    extras = [signature.fields[name].json_schema_extra for name in ("question", "passages", "answer")]
    descriptions: list[object] = [extra["desc"] if isinstance(extra, dict) else None for extra in extras]

    assert descriptions == ["the user's question", "${passages}", "how many passages hold it"]


def test_chain_of_thoughts_reasoning_is_written_or_dspys_default(ruby: Ruby) -> None:
    """Written reasoning asks for a string field; left out, DSPy's own Reasoning."""
    written = build.predictor(described("chain_of_thought", "written"), ruby).leaf.signature
    default = build.predictor(described("chain_of_thought", None), ruby).leaf.signature

    assert written.fields["reasoning"].annotation is str
    assert default.fields["reasoning"].annotation is dspy.Reasoning


def test_a_react_is_dspys_own_its_task_in_its_text_and_texts_given_last_on_its_leaf(ruby: Ruby) -> None:
    """The signature's text goes into ReAct's own, as cleandoc reads it; a text given goes last, raw, on `react`."""
    lookup = Tool(name="lookup", args=[ToolArg(name="key", type="str", required=True)])
    fields = [Field(name="question", role="input"), Field(name="answer", role="output")]
    react = Predictor(kind="react", fields=fields, tools=[lookup], max_iters=4, task=RESHAPED[1])
    built = build.predictor(react, ruby)
    module = built.module

    assert isinstance(module, dspy.ReAct)
    assert (built.leaf, module.max_iters, list(module.tools)) == (module.react, 4, ["lookup", "submit"])
    assert facts.instruction(built.leaf).startswith("Answer from the passages.\n- be brief\n- say when")

    given = build.predictor(dataclasses.replace(react, instructions=RESHAPED[2]), ruby)
    plain = build.predictor(dataclasses.replace(react, max_iters=None, task=None), ruby).module

    assert facts.instruction(given.leaf) == RESHAPED[2]
    assert isinstance(plain, dspy.ReAct)
    assert (plain.max_iters, facts.instruction(plain.react).split("\n")[0]) == (
        20,
        "Given the fields `question`, produce the fields `answer`.",
    )


def test_a_key_only_one_kind_takes_is_refused_on_any_other(ruby: Ruby) -> None:
    """A ReAct's tools, turns and task, and a ChainOfThought's reasoning: DSPy would build another kind without."""
    plain = described("predict", None)
    strays = [
        (dataclasses.replace(plain, tools=[]), "a predict takes no tools"),
        (dataclasses.replace(plain, max_iters=4), "a predict takes no max_iters"),
        (dataclasses.replace(described("chain_of_thought", None), task="Answer."), "a chain_of_thought takes no task"),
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


def test_an_lm_is_built_with_its_options_and_the_key_api_key_env_names(monkeypatch: pytest.MonkeyPatch) -> None:
    """An LM gets its options whole, and its key from the variable api_key_env names."""
    monkeypatch.setenv("TASK_KEY", "from-the-environment")
    described = LM(model="openai/gpt-4.1-mini", options={"temperature": TEMPERATURE}, api_key_env="TASK_KEY")

    lm = build.LMTable().get(described)

    assert lm.model == "openai/gpt-4.1-mini"
    assert lm.kwargs["temperature"] == TEMPERATURE
    assert lm.kwargs["api_key"] == "from-the-environment"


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


def test_a_dummy_lm_is_dspys_own_with_the_options_given_and_its_adapter(ruby: Ruby) -> None:
    """DSPy's own DummyLM, with each option given and the adapter it formats by; none given leaves DSPy's defaults."""
    keyed: dict[str, Values] = {"crashes": {"category": "bug"}}
    given = DummyLM(answers=keyed, follow_examples=True, reasoning=True, adapter=Adapter(kind="json", options={}))
    lm = build.dummy_lm(given, ruby)
    plain = build.dummy_lm(DummyLM(answers=keyed), ruby)

    assert isinstance(lm, dummies.DummyLM)
    assert (lm.answers, lm.follow_examples, lm.reasoning, type(lm.adapter)) == (keyed, True, True, dspy.JSONAdapter)
    assert (plain.follow_examples, plain.reasoning, plain.adapter) == (False, False, None)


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
