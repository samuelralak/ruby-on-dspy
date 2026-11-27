"""The first callback of every request's model calls: none starts once its request, up the chain, has stopped."""

import threading
from dataclasses import dataclass, field
from typing import override

import dspy
from dspy.utils.callback import BaseCallback

from dspy_rb.server import traffic
from dspy_rb.server.traffic import Exchange


@dataclass
class Gate(BaseCallback):
    """Refuses a model call whose request, up its chain, has stopped; in attach mode, holds the call's permit."""

    # In attach mode, one permit for each model call in flight, at most the host's threads.
    permits: threading.Semaphore | None = None

    # Permits taken for calls whose later start hooks have yet to run, by call; a host's stop raised there leaves its
    # call's permit here, for the request's end to give back.
    _pending: dict[str, Exchange] = field(init=False, default_factory=dict[str, Exchange])

    # Calls past every start hook, each holding its permit until its end.
    _held: set[str] = field(init=False, default_factory=set[str])
    _lock: threading.Lock = field(init=False, default_factory=threading.Lock)

    # First, since DSPy runs start hooks before its try (utils/callback.py:406-414): a later hook's start would be left
    # without an end. Halted is a BaseException, which DSPy's start hooks do not catch (utils/callback.py:336).
    @override
    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Raise Halted before the call is sent, when its request has stopped, whether before or while it waits."""
        exchange = traffic.current()

        if exchange is None:
            return

        self._refuse(exchange)

        if self.permits is None:
            return

        self.permits.acquire()

        # No model call once a request has answered or been cancelled, though it stopped while this one waited.
        try:
            self._refuse(exchange)
        except traffic.Halted:
            self.permits.release()
            raise

        with self._lock:
            self._pending[call_id] = exchange

    @override
    def on_lm_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None:
        """Give back the permit the call held."""
        with self._lock:
            held = call_id in self._held

            self._held.discard(call_id)

        if held and self.permits is not None:
            self.permits.release()

    def claim(self, call_id: str) -> None:
        """Hold the permit of a call whose start hooks have all run, so its end gives it back."""
        with self._lock:
            if self._pending.pop(call_id, None) is not None:
                self._held.add(call_id)

    def reclaim(self, exchange: Exchange) -> None:
        """Give back, as a request ends, the permits of its calls that a later start hook stopped before they ran."""
        with self._lock:
            unclaimed = [call for call, each in self._pending.items() if each is exchange]

            for call in unclaimed:
                del self._pending[call]

        if self.permits is not None:
            for _ in unclaimed:
                self.permits.release()

    def _refuse(self, exchange: Exchange) -> None:
        if exchange.stopped():
            raise traffic.Halted
