"""A stand-in model in DSPy's chat format, its LM, the text a request sends, and a callback that counts its calls."""

import asyncio
import re
import threading
from collections.abc import Iterator
from dataclasses import dataclass, field
from typing import Final

import dspy
from dspy.lm15 import Message, Request, Response, TextPart, Usage, response_to_events
from dspy.utils.callback import BaseCallback

from tests.support.bounds import WAIT

# The chat adapter's closing line names the output fields.
OUTPUTS: Final = re.compile(r"Respond with the corresponding output fields, starting with the field (.*?), and then")
FIELD: Final = re.compile(r"\[\[ ## (\w+) ## \]\]")
CACHE_READ: Final = 3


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

    def stream(self, request: Request) -> Iterator[object]:
        """Answer `request` as the script says, as a stream of DSPy's events, as a program DSPy streams asks."""
        return response_to_events(self.complete(request))


@dataclass
class AsyncEngine:
    """The async side of `engine`, answering after `delay` seconds, never holding its loop meanwhile."""

    engine: Engine
    delay: float = 0.0

    async def complete(self, request: Request) -> Response:
        """Answer `request` as `engine` does, after the delay."""
        await asyncio.sleep(self.delay)

        return self.engine.complete(request)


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
