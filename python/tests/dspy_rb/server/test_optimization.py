"""DSPy's optimizers on a Ruby program's stand-in and on a lone predictor, as DSPy runs them on Python's."""

from typing import get_args, get_type_hints

import dspy

from dspy_rb.server import conversion, optimization
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire.shapes import (
    Compile,
    Field,
    LabeledFewShotCompile,
    LabeledFewShotOptions,
    Part,
    Predictor,
    RubyProgram,
)

QA = [Field(name="question", role="input"), Field(name="answer", role="output")]
PROGRAM = RubyProgram(
    ruby="TwoStep",
    parts=[
        Part(path="query", predictor=Predictor(kind="predict", fields=QA)),
        Part(path="answer", predictor=Predictor(kind="chain_of_thought", fields=QA)),
    ],
)
TRAINSET = [dspy.Example(question=f"Question {n}?", answer=f"Answer {n}").with_inputs("question") for n in range(5)]


class _TwoStep(dspy.Module):
    def __init__(self) -> None:
        super().__init__()
        self.query = dspy.Predict("question -> answer")
        self.answer = dspy.ChainOfThought("question -> answer")


def compile_request(student: Predictor | RubyProgram, **compiling: bool) -> Compile:
    """Ask LabeledFewShot for two demos a predictor, with the compile's options given."""
    return Compile(
        id=1,
        optimizer=LabeledFewShotOptions(k=2),
        compiling=LabeledFewShotCompile(**compiling),
        student=student,
        trainset=[conversion.wire_example(each) for each in TRAINSET],
    )


def drawn(program: dspy.Module) -> list[tuple[str, list[str]]]:
    """Give each predictor's demos by their question."""
    return [(name, [each.question for each in leaf.demos]) for name, leaf in program.named_predictors()]


def test_labeled_few_shot_draws_for_a_ruby_program_what_it_draws_for_the_same_python_program(ruby: Ruby) -> None:
    read = optimization.compiled(compile_request(PROGRAM), ruby).state
    native = dspy.LabeledFewShot(k=2).compile(_TwoStep(), trainset=TRAINSET)

    assert [(each.name, [demo.record["question"] for demo in each.demos]) for each in read.predictors] == drawn(native)
    assert read.compiled is False


def test_the_compiles_own_options_reach_dspy(ruby: Ruby) -> None:
    lone = Predictor(kind="predict", fields=QA)
    [read] = optimization.compiled(compile_request(lone, sample=False), ruby).state.predictors

    assert [each.record["question"] for each in read.demos] == ["Question 0?", "Question 1?"]


def test_the_optimizers_are_the_wires_own_names() -> None:
    assert set(optimization.OPTIMIZERS) == set(get_args(get_type_hints(LabeledFewShotOptions)["name"]))
