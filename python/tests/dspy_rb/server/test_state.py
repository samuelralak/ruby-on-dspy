"""A compiled program read back: demos as Examples, text only when changed, the mark, and what Ruby cannot hold."""

import re
from collections.abc import Callable

import dspy
import pytest

from dspy_rb.server import build, conversion, state
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire.lines import RefusedError
from dspy_rb.wire.shapes import Field, Part, Predictor, PredictorState, ProgramState, RubyProgram

QA = [Field(name="question", role="input"), Field(name="answer", role="output")]
QUERY = Part(path="query", predictor=Predictor(kind="predict", fields=QA))
ANSWER = Part(path="answer", predictor=Predictor(kind="chain_of_thought", fields=QA, instructions="Answer briefly."))
PROGRAM = RubyProgram(ruby="TwoStep", parts=[QUERY, ANSWER])
DEMO = dspy.Example(question="What is 2+2?", answer="4").with_inputs("question")


def leaves(program: dspy.Module) -> dict[str, dspy.Predict]:
    """Give each predictor DSPy's optimizers see, by name."""
    return dict(program.named_predictors())


def test_each_predictor_reads_back_by_name_its_demos_as_examples_and_its_text_only_when_changed(ruby: Ruby) -> None:
    result = build.program(PROGRAM, ruby)
    taught = leaves(result)

    taught["query"].demos = [DEMO]
    taught["answer.predict"].signature = taught["answer.predict"].signature.with_instructions("New.")

    assert state.read(result, PROGRAM, ruby) == ProgramState(
        predictors=[
            PredictorState(name="query", demos=[conversion.wire_example(DEMO)]),
            PredictorState(name="answer.predict", instructions="New.", demos=[]),
        ],
        compiled=False,
    )


def test_a_lone_predictor_reads_back_by_dspys_name_marked_as_dspy_marked_it(ruby: Ruby) -> None:
    described = Predictor(kind="chain_of_thought", fields=QA)
    result = build.program(described, ruby)

    result._compiled = True  # noqa: SLF001 - as an optimizer marks what it gives.

    assert state.read(result, described, ruby) == ProgramState(
        predictors=[PredictorState(name="predict", demos=[])],
        compiled=True,
    )


def test_a_compiled_sub_modules_predictors_are_not_read_back(ruby: Ruby) -> None:
    frozen = Part(path="answer", predictor=Predictor(kind="chain_of_thought", fields=QA, compiled=True))
    described = RubyProgram(ruby="TwoStep", parts=[QUERY, frozen])

    assert [each.name for each in state.read(build.program(described, ruby), described, ruby).predictors] == ["query"]


def test_a_demo_the_wire_reshapes_is_no_difference(ruby: Ruby) -> None:
    demo = dspy.Example(question="q", answer="a", titles={"Zeta", "Alpha"}, pair=("x", 1), scores={1: 0.5})
    result = build.program(PROGRAM, ruby)

    leaves(result)["query"].demos = [demo]

    [read, _] = state.read(result, PROGRAM, ruby).predictors

    assert read.demos[0].record == {
        "question": "q",
        "answer": "a",
        "titles": ["Alpha", "Zeta"],
        "pair": ["x", 1],
        "scores": {"1": 0.5},
    }


def _lm(leaf: dspy.Predict) -> None:
    setattr(leaf, "lm", dspy.LM("openai/gpt-4.1-mini"))  # noqa: B010 - DSPy's Predict declares no lm in its stub.


def _traces(leaf: dspy.Predict) -> None:
    setattr(leaf, "traces", [{"question": "?"}])  # noqa: B010 - nor its traces.


def _train(leaf: dspy.Predict) -> None:
    setattr(leaf, "train", [{"question": "?"}])  # noqa: B010 - nor its train.


def _prefix(leaf: dspy.Predict) -> None:
    leaf.signature = leaf.signature.with_updated_fields("answer", prefix="Reply:")


def _description(leaf: dspy.Predict) -> None:
    leaf.signature = leaf.signature.with_updated_fields("question", desc="What was asked.")


@pytest.mark.parametrize(
    ("change", "where"),
    [
        (_lm, "query's lm"),
        (_traces, "query's traces"),
        (_train, "query's train"),
        (_prefix, "query's signature.fields[1].prefix"),
        (_description, "query's signature.fields[0].description"),
    ],
)
def test_state_a_ruby_program_cannot_hold_is_refused_naming_the_predictor_and_the_key(
    ruby: Ruby,
    change: Callable[[dspy.Predict], None],
    where: str,
) -> None:
    result = build.program(PROGRAM, ruby)

    change(leaves(result)["query"])

    with pytest.raises(RefusedError, match=f"^a Ruby program cannot hold the compiled {re.escape(where)}$"):
        state.read(result, PROGRAM, ruby)


def test_a_predictor_ruby_does_not_hold_is_refused_by_its_name(ruby: Ruby) -> None:
    result = build.program(PROGRAM, ruby)

    setattr(result, "extra", dspy.Predict("question -> answer"))  # noqa: B010 - as an optimizer might add one.

    with pytest.raises(RefusedError, match=r"^a Ruby program cannot hold the compiled extra$"):
        state.read(result, PROGRAM, ruby)
