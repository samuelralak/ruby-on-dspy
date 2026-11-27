"""Building DSPy's objects from descriptions: raw instructions on every kind, fields, reasoning, LMs, adapters."""

import dspy
import pytest

from dspy_rb.server import build, facts
from dspy_rb.wire.lines import RefusedError
from dspy_rb.wire.shapes import LM, Adapter, Field, Predictor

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
    Field(name="answer", role="output", type="int"),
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
def test_instructions_are_held_raw_on_every_kind(kind: str, reasoning: str | None, text: str) -> None:
    """Each reshaped text is held byte for byte, on every predictor kind."""
    built = build.predictor(described(kind, reasoning, text))

    assert facts.instruction(built.leaf) == text


@pytest.mark.parametrize(("kind", "reasoning"), KINDS)
def test_no_instructions_leave_dspys_default(kind: str, reasoning: str | None) -> None:
    """No instructions leave DSPy's own default."""
    built = build.predictor(described(kind, reasoning))

    assert facts.instruction(built.leaf) == "Given the fields `question`, `passages`, produce the fields `answer`."


def test_fields_keep_their_order_type_and_description_only_when_given() -> None:
    """Fields keep their order and type, and a description only when one was given."""
    signature = build.predictor(described("predict", None)).leaf.signature

    assert list(signature.fields) == ["question", "passages", "answer"]
    assert signature.fields["answer"].annotation is int
    question = signature.fields["question"].json_schema_extra
    passages = signature.fields["passages"].json_schema_extra

    assert isinstance(question, dict)
    assert isinstance(passages, dict)
    assert question["desc"] == "the user's question"
    assert passages["desc"] == "${passages}"


def test_chain_of_thoughts_reasoning_is_written_or_dspys_default() -> None:
    """Written reasoning asks for a string field; left out, DSPy's own Reasoning."""
    written = build.predictor(described("chain_of_thought", "written")).leaf.signature
    default = build.predictor(described("chain_of_thought", None)).leaf.signature

    assert written.fields["reasoning"].annotation is str
    assert default.fields["reasoning"].annotation is dspy.Reasoning


def test_the_lm_table_builds_each_description_once_and_drops_the_least_recent(monkeypatch: pytest.MonkeyPatch) -> None:
    """Each description's LM is built once and kept, the least recently used dropped past the bound."""
    monkeypatch.setattr(build, "KEPT_LMS", 2)
    lms = build.LMs()
    first, second, third = (LM(model=f"openai/m{index}", options={"cache": False}) for index in range(3))

    kept = lms.get(first)

    assert lms.get(LM(model="openai/m0", options={"cache": False})) is kept
    lms.get(second)
    lms.get(third)

    assert lms.get(first) is not kept


def test_an_lm_is_built_with_its_options_and_the_key_api_key_env_names(monkeypatch: pytest.MonkeyPatch) -> None:
    """An LM gets its options whole, and its key from the variable api_key_env names."""
    monkeypatch.setenv("TASK_KEY", "from-the-environment")

    lm = build.LMs().get(LM(model="openai/gpt-4.1-mini", options={"temperature": TEMPERATURE}, api_key_env="TASK_KEY"))

    assert lm.model == "openai/gpt-4.1-mini"
    assert lm.kwargs["temperature"] == TEMPERATURE
    assert lm.kwargs["api_key"] == "from-the-environment"


@pytest.mark.parametrize(
    ("description", "reason"),
    [
        (LM(model="openai/gpt-4.1-mini", options={"api_key": "k"}), "an api_key option"),
        (LM(model="openai/gpt-4.1-mini", options={}, api_key_env="NOT_SET_ANYWHERE"), "NOT_SET_ANYWHERE"),
    ],
)
def test_a_key_in_a_request_or_a_variable_not_set_is_refused(description: LM, reason: str) -> None:
    """A key in a request, or a variable that is not set, is refused."""
    with pytest.raises(RefusedError, match=reason):
        build.LMs().get(description)


def test_an_adapter_is_dspys_own_with_its_options() -> None:
    """An adapter is DSPy's own class, with its options."""
    adapter = build.adapter(Adapter(kind="chat", options={"use_json_adapter_fallback": False}))

    assert isinstance(adapter, dspy.ChatAdapter)
    assert adapter.use_json_adapter_fallback is False
