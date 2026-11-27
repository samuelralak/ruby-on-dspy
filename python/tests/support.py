"""What the tests share: a stand-in model, an LM on it, a stand-in Ruby peer, and predictor descriptions."""

import json
import os
import re
import select
import threading
from dataclasses import dataclass, field
from typing import Final

import dspy
from dspy.lm15 import Message, Request, Response, TextPart, Usage

from dspy_rb.wire import lines
from dspy_rb.wire.channel import Channel
from dspy_rb.wire.shapes import JsonValue, Reply

# The chat adapter's closing line names the output fields.
OUTPUTS: Final = re.compile(r"Respond with the corresponding output fields, starting with the field (.*?), and then")
FIELD: Final = re.compile(r"\[\[ ## (\w+) ## \]\]")
CACHE_READ: Final = 3


@dataclass
class Engine:
    """A stand-in model in DSPy's chat format, answering each output field from `answers`."""

    answers: dict[str, str] = field(default_factory=dict[str, str])
    error: BaseException | None = None
    gate: threading.Event | None = None
    requests: list[Request] = field(default_factory=list[Request])

    def complete(self, request: Request) -> Response:
        """Answer `request` as the script says, keeping it."""
        self.requests.append(request)

        if self.gate is not None:
            self.gate.wait()

        if self.error is not None:
            raise self.error

        asked = OUTPUTS.search(text(request))
        names = FIELD.findall(asked.group(1)) if asked else []
        body = "".join(f"[[ ## {name} ## ]]\n{self.answers.get(name, 'x')}\n\n" for name in names)

        return Response(
            id=None,
            model="standin-1",
            message=Message.assistant([TextPart(body + "[[ ## completed ## ]]")]),
            finish_reason="stop",
            usage=Usage(input_tokens=40, output_tokens=8, total_tokens=48, cache_read_tokens=CACHE_READ),
        )


def lm(engine: Engine) -> dspy.LM:
    """Make a DSPy LM on `engine`, uncached and without retries."""
    return dspy.LM("standin/model", engine=engine, cache=False, num_retries=0, temperature=1.0, max_tokens=1000)


class Peer:
    """Ruby's side of a channel: request lines in, reply lines out, each reply read back through the definition."""

    def __init__(self) -> None:
        """Open the two pipes and the server's channel on their other ends."""
        requests, writer = os.pipe()
        reader, replies = os.pipe()

        self.channel = Channel.opened(requests, replies)
        self._writer = os.fdopen(writer, "w", encoding="utf-8")
        self._reader = os.fdopen(reader, "r", encoding="utf-8")

    def send(self, line: str) -> None:
        """Write one request line."""
        self._writer.write(line + "\n")
        self._writer.flush()

    def send_json(self, request: dict[str, JsonValue]) -> None:
        """Write `request` as its line."""
        self.send(json.dumps(request))

    def ask(self, request: dict[str, JsonValue]) -> Reply:
        """Write `request` and read the next reply."""
        self.send_json(request)
        return self.reply()

    def reply(self) -> Reply:
        """Read the next reply back through the wire's definition."""
        return lines.read(self._reader.readline(), "reply")

    def reply_within(self, seconds: float) -> Reply | None:
        """Read the next reply, or None when none comes within `seconds`."""
        ready, _, _ = select.select([self._reader], [], [], seconds)

        return self.reply() if ready else None

    def rest(self) -> list[Reply]:
        """Read every reply left, until the server closes its end."""
        return [lines.read(line, "reply") for line in self._reader]

    def end(self) -> None:
        """Close Ruby's request end: the server reads the end of its input."""
        if not self._writer.closed:
            self._writer.close()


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


def text(request: Request) -> str:
    """All the text `request` sends."""
    return "".join(part.text for message in request.messages for part in message.parts if isinstance(part, TextPart))
