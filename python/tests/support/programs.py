"""What a test asks a server to run: a predictor's description, and a program that asks Ruby first."""

import threading
from typing import Final

import dspy
import pytest

from dspy_rb.server import build
from dspy_rb.server.ruby import Ruby
from dspy_rb.server.serve import Server
from dspy_rb.wire.shapes import JsonValue, Predictor, ToolCall

# The instructions that mark a call for the program that asks Ruby.
ASKS: Final = "Ask Ruby first."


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

    def built(description: Predictor, ruby: Ruby) -> build.Built:
        if description.instructions != ASKS:
            return original(description, ruby)

        return build.Built(module=program, leaf=program.answer)

    monkeypatch.setattr(build, "predictor", built)

    return program
