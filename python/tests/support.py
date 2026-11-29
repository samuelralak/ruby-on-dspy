"""What the tests share: a stand-in model and its LM, a stand-in Ruby peer, predictors, a program that calls back."""

import json
import os
import queue
import re
import threading
import time
from collections.abc import Callable
from dataclasses import dataclass, field
from typing import Final, TextIO

import dspy
import pytest
from dspy.lm15 import Message, Request, Response, TextPart, Usage
from dspy.utils.callback import BaseCallback

from dspy_rb.server import build
from dspy_rb.server.ruby import Ruby
from dspy_rb.server.serve import Server
from dspy_rb.server.traffic import Exchange
from dspy_rb.values import Malformed
from dspy_rb.wire import lines
from dspy_rb.wire.channel import Channel
from dspy_rb.wire.shapes import Alive, Call, Callback, JsonValue, Pooled, Predictor, Progress, Reply, ToolCall

# The chat adapter's closing line names the output fields.
OUTPUTS: Final = re.compile(r"Respond with the corresponding output fields, starting with the field (.*?), and then")
FIELD: Final = re.compile(r"\[\[ ## (\w+) ## \]\]")
CACHE_READ: Final = 3

# Seconds a test waits for one line of Python's before it fails.
WAIT: Final = 10

# The instructions that mark a call for the program that asks Ruby.
ASKS: Final = "Ask Ruby first."

# Python's lines a test reads: any but its alive lines, which the peer counts apart.
type Heard = Reply | Progress | Callback


@dataclass
class Engine:
    """A stand-in model in DSPy's chat format, answering each output field from `answers`, or with `raw` text."""

    answers: dict[str, str] = field(default_factory=dict[str, str])
    error: BaseException | None = None
    gate: threading.Event | None = None
    raw: str | None = None

    # What the provider says the call cost, as LiteLLM reports a bill DSPy then takes as its own (clients/costs.py:38).
    cost: float | None = None
    requests: list[Request] = field(default_factory=list[Request])
    threads: list[int] = field(default_factory=list[int])

    def complete(self, request: Request) -> Response:
        """Answer `request` as the script says, keeping it and the thread it came on."""
        self.requests.append(request)
        self.threads.append(threading.get_ident())

        # Bounded, so a test that fails before opening the gate leaves no thread waiting for good.
        if self.gate is not None:
            self.gate.wait(WAIT)

        if self.error is not None:
            raise self.error

        asked = OUTPUTS.search(text(request))
        names = FIELD.findall(asked.group(1)) if asked else []
        fields = "".join(f"[[ ## {name} ## ]]\n{self.answers.get(name, 'x')}\n\n" for name in names)
        body = fields + "[[ ## completed ## ]]" if self.raw is None else self.raw

        return Response(
            id=None,
            model="standin-1",
            message=Message.assistant([TextPart(body)]),
            finish_reason="stop",
            usage=Usage(input_tokens=40, output_tokens=8, total_tokens=48, cache_read_tokens=CACHE_READ),
            provider_data=None if self.cost is None else {"_hidden_params": {"response_cost": self.cost}},
        )


def lm(engine: Engine, **options: object) -> dspy.LM:
    """Make a DSPy LM on `engine`, uncached and without retries, with any other of DSPy's options given."""
    return dspy.LM(
        "standin/model",
        engine=engine,
        cache=False,
        num_retries=0,
        temperature=1.0,
        max_tokens=1000,
        **options,
    )


class Peer:
    """Ruby's side of a channel: its lines out, Python's lines in on a thread of their own, each read back checked."""

    def __init__(self) -> None:
        """Open the two pipes and the server's channel on their other ends, and start reading Python's lines."""
        requests, writer = os.pipe()
        reader, replies = os.pipe()

        self.channel = Channel.opened(requests, replies)
        self.progress: list[Progress] = []

        # Python's alive lines, counted apart from the lines a test reads.
        self.alive = 0
        self._writer = os.fdopen(writer, "w", encoding="utf-8")
        self._lines: queue.Queue[str | None] = queue.Queue()

        threading.Thread(target=self._read, args=(os.fdopen(reader, "r", encoding="utf-8"),), daemon=True).start()

    def send(self, line: str) -> None:
        """Write one request line."""
        self._writer.write(line + "\n")
        self._writer.flush()

    def send_json(self, request: dict[str, JsonValue]) -> None:
        """Write `request` as its line."""
        self.send(json.dumps(request))

    def ask(self, request: dict[str, JsonValue]) -> Heard:
        """Write `request` and read the next line that is no model call."""
        self.send_json(request)
        return self.reply()

    def line(self, seconds: float = WAIT) -> Heard | None:
        """Read Python's next line, or None at the end of its output; a test fails rather than waits for good."""
        try:
            read = self._lines.get(timeout=seconds)
        except queue.Empty:
            message = f"Python wrote no line within {seconds} s"

            raise TimeoutError(message) from None

        if read is None:
            return None

        parsed = lines.read(read, "from_python")

        assert not isinstance(parsed, Malformed), parsed.reply.reason
        assert not isinstance(parsed, Alive)

        return parsed

    def reply(self) -> Heard:
        """Read Python's next line that is no model call, keeping the model calls before it."""
        read = self.reply_within(WAIT)

        if read is None:
            message = f"Python wrote no reply within {WAIT} s"

            raise TimeoutError(message)

        return read

    def reply_within(self, seconds: float) -> Heard | None:
        """Read the next line that is no model call, or None when none comes within `seconds`."""
        try:
            while isinstance(read := self.line(seconds), Progress):
                self.progress.append(read)
        except TimeoutError:
            return None

        return read

    def calls(self, request: int) -> list[Call]:
        """Give the model calls Python wrote for `request` so far."""
        return [each.call for each in self.progress if each.id == request]

    def rest(self) -> list[Heard]:
        """Read every line left that is no model call, until the server closes its end."""
        read: list[Heard] = []

        while (each := self.line()) is not None:
            read.append(each)

        self.progress.extend(each for each in read if isinstance(each, Progress))

        return [each for each in read if not isinstance(each, Progress)]

    def _read(self, reader: TextIO) -> None:
        with reader:
            for line in reader:
                if isinstance(lines.read(line, "from_python"), Alive):
                    self.alive += 1
                else:
                    self._lines.put(line)

        self._lines.put(None)

    def end(self) -> None:
        """Close Ruby's request end: the server reads the end of its input."""
        if not self._writer.closed:
            self._writer.close()


def unserved(request: Pooled, exchange: Exchange) -> None:
    """Serve no nested request, for a test that makes none."""
    del request, exchange


def wait_until(condition: Callable[[], object], seconds: float = WAIT) -> None:
    """Return once `condition` holds; a test fails rather than waits for good."""
    ends = time.monotonic() + seconds

    while not condition():
        if time.monotonic() > ends:
            message = f"not within {seconds} s"

            raise TimeoutError(message)

        time.sleep(0.01)


def shut(server: Server) -> None:
    """End a server's pool within a bound: what a failing test left waiting is woken, and nothing queued starts."""
    draining = threading.Thread(target=server.drain, kwargs={"cancel": True}, daemon=True)
    ends = time.monotonic() + WAIT

    server.ruby.lose()
    draining.start()

    while draining.is_alive() and time.monotonic() < ends:
        # A permit never given back would keep a pool thread waiting for good.
        if server.gate.permits is not None:
            server.gate.permits.release()

        draining.join(0.01)

    assert not draining.is_alive(), f"the server's pool did not end within {WAIT} s"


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


@dataclass
class Meter(BaseCallback):
    """A host's callback that counts the model calls it saw start and end."""

    starts: list[str] = field(default_factory=list[str])
    ends: list[str] = field(default_factory=list[str])

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Note the call's start."""
        del instance, inputs
        self.starts.append(call_id)

    def on_lm_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None:
        """Note the call's end."""
        del outputs, exception
        self.ends.append(call_id)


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
