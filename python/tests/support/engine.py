"""A stand-in model in DSPy's chat format, paced or not, its LM, the text a request sends, and a host's callbacks."""

import asyncio
import contextlib
import re
import threading
import time
from collections.abc import Generator, Iterator
from dataclasses import dataclass, field
from typing import Final, Protocol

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


@dataclass
class Gauge:
    """The calls the engines sharing it are answering: how many now, and the most at once."""

    now: int = 0
    most: int = 0
    _lock: threading.Lock = field(default_factory=threading.Lock)

    @contextlib.contextmanager
    def answering(self) -> Generator[None]:
        """Count one call while it is answered."""
        with self._lock:
            self.now += 1
            self.most = max(self.most, self.now)

        try:
            yield
        finally:
            with self._lock:
                self.now -= 1


@dataclass
class Paced(Engine):
    """An engine that answers after a pause, sync or async, counting on its gauge the calls it answers at once."""

    pause: float = 0.05
    gauge: Gauge = field(default_factory=Gauge)

    def complete(self, request: Request) -> Response:
        """Answer after the pause."""
        with self.gauge.answering():
            time.sleep(self.pause)

            return super().complete(request)

    async def acomplete(self, request: Request) -> Response:
        """Answer after the pause, without holding the loop."""
        with self.gauge.answering():
            await asyncio.sleep(self.pause)

            return super().complete(request)


@dataclass
class AsyncPaced:
    """The async side of a paced engine."""

    paced: Paced

    async def complete(self, request: Request) -> Response:
        """Answer as the paced engine does, on the loop."""
        return await self.paced.acomplete(request)


class Lms(Protocol):
    """What the `lms` fixture gives: have each server build the LMs given, by the model a description names."""

    def __call__(self, **lms: dspy.BaseLM) -> None:
        """Serve each LM under its name."""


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


@dataclass
class Ledger(BaseCallback):
    """A host's ledger as an LM's own callback: admits each call as it starts, settles it as it ends."""

    most: int = 0
    _admitted: int = 0
    _lock: threading.Lock = field(default_factory=threading.Lock)

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Admit the call, noting the most admitted at once."""
        del call_id, instance, inputs

        with self._lock:
            self._admitted += 1
            self.most = max(self.most, self._admitted)

    def on_lm_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None:
        """Settle the call."""
        del call_id, outputs, exception

        with self._lock:
            self._admitted -= 1
