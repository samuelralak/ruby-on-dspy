"""What a test asks a server to run: predictors and a program's parts described, and programs as users write them."""

import threading
from typing import Final, Literal

import dspy
import pytest

from dspy_rb.server import build
from dspy_rb.server.ruby import Ruby
from dspy_rb.server.serve import Server
from dspy_rb.wire.shapes import Field, JsonValue, Part, Predictor, ToolCall

# The instructions that mark a call for the program that asks Ruby.
ASKS: Final = "Ask Ruby first."

# A question in, an answer out.
QA: Final = [Field(name="question", role="input"), Field(name="answer", role="output")]


def predictor(
    *,
    kind: str = "predict",
    instructions: str | None = None,
    reasoning: str | None = None,
    answer_type: str | None = None,
) -> dict[str, JsonValue]:
    """Describe a predictor with a described question and an answer."""
    answer: dict[str, JsonValue] = {"name": "answer", "role": "output"}

    if answer_type is not None:
        answer["type"] = answer_type

    description: dict[str, JsonValue] = {
        "kind": kind,
        "fields": [
            {"name": "question", "role": "input", "desc": "the user's question"},
            answer,
        ],
    }

    if instructions is not None:
        description["instructions"] = instructions

    if reasoning is not None:
        description["reasoning"] = reasoning

    return description


def part(path: str, kind: Literal["predict", "chain_of_thought", "react"], *, compiled: bool = False) -> Part:
    """Describe a part of a Ruby program at `path`: a predictor of `kind` over QA, marked compiled if said."""
    return Part(path=path, predictor=Predictor(kind=kind, fields=QA, compiled=compiled or None))


class Inner(dspy.Module):
    """Ruby's Inner as a Python user writes it: a ChainOfThought at `answer`."""

    def __init__(self) -> None:
        """Make the ChainOfThought."""
        super().__init__()
        self.answer = dspy.ChainOfThought("question -> answer")


class Nested(dspy.Module):
    """Ruby's Nested as a Python user writes it, with a ReAct beside it."""

    def __init__(self) -> None:
        """Make a Predict held at `first` and `again`, an Inner, and a ReAct."""
        super().__init__()
        self.first = dspy.Predict("question -> answer")
        self.inner = Inner()
        self.again = self.first
        self.agent = dspy.ReAct("question -> answer", tools=[])


class AsksRuby(dspy.Module):
    """A program that asks Ruby's `lookup` tool with its question, then answers that question with what Ruby said."""

    def __init__(self, ruby: Ruby) -> None:
        """Hold the server's callbacks (DSPy reads a module's own `callbacks`), and the predictor that answers."""
        super().__init__()
        self.ruby = ruby
        self.answer = dspy.Predict("question -> answer")
        self.threads: list[int] = []
        self.traces: list[list[tuple[dspy.Predict, dict[str, object], dspy.Prediction]]] = []

    def forward(self, question: str) -> dspy.Prediction:
        """Ask Ruby, raising here what its answer stands for, then answer with Ruby's value."""
        self.threads.append(threading.get_ident())

        def lookup(callback: int, request: int) -> ToolCall:
            return ToolCall(id=callback, request=request, tool="lookup", args={"question": question})

        outcome = self.ruby.ask(lookup)

        self.traces.append(list(dspy.settings.trace or []))

        if isinstance(outcome, BaseException):
            raise outcome

        return self.answer(question=str(outcome.value))


def asking(monkeypatch: pytest.MonkeyPatch, server: Server) -> AsksRuby:
    """Have each call `server` serves whose instructions are ASKS run one AsksRuby program; the rest are DSPy's own."""
    program = AsksRuby(server.ruby)
    original = build.predictor

    def built(description: Predictor, ruby: Ruby, *, lms: build.LMTable | None) -> build.Built:
        if description.instructions != ASKS:
            return original(description, ruby, lms=lms)

        return build.Built(module=program, leaf=program.answer)

    monkeypatch.setattr(build, "predictor", built)

    return program
