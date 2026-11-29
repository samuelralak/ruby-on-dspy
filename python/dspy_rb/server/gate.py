"""The first callback of every request's model calls: none starts once its request, up the chain, has stopped."""

import threading
from dataclasses import dataclass, field
from typing import cast, override

import dspy
from dspy.utils.callback import BaseCallback

from dspy_rb.server import traffic
from dspy_rb.server.traffic import Exchange


class NoPermit(BaseException):
    """No permit came free within the host's deadline, so the call is never made; DSPy's handlers let it through."""


@dataclass
class Gate(BaseCallback):
    """Refuses a model call whose request, up its chain, has stopped; in attach mode, holds the call's permit."""

    # In attach mode, one permit for each model call in flight, at most the host's threads.
    permits: threading.Semaphore | None = None

    # In attach mode, the host's deadline: the longest a call waits for a permit, so one a stop kept fails later calls
    # instead of leaving them, the server's drain and the interpreter's exit waiting for good.
    deadline: float = 0.0

    # Calls past the gate whose request's later start hooks have yet to run, then calls the recorder claimed: each gives
    # its permit back at its own end, whether that comes in a guarded host's start hook or once the call is made.
    _pending: set[str] = field(init=False, default_factory=set[str])
    _held: set[str] = field(init=False, default_factory=set[str])
    _lock: threading.Lock = field(init=False, default_factory=threading.Lock)

    # First, since DSPy runs start hooks before its try (utils/callback.py:406-414): a later hook's start would be left
    # without an end. Halted is a BaseException, which DSPy's start hooks do not catch (utils/callback.py:336).
    @override
    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Raise Halted before the call is sent once its request has stopped; NoPermit when no permit comes in time."""
        exchange = traffic.current()

        if exchange is None:
            return

        self._refuse(exchange)

        if self.permits is None:
            return

        if not self.permits.acquire(timeout=self.deadline):
            message = (
                f"no permit for a model call came free within the host's deadline of {self.deadline:g} s: every permit "
                "was busy that long, or a stop kept one; a stop raised by an LM's own callback, or by a callback added "
                "during a request, keeps its permit until the host restarts"
            )

            raise NoPermit(message)

        # No model call once a request has answered or been cancelled, though it stopped while this one waited.
        try:
            self._refuse(exchange)
        except traffic.Halted:
            self.permits.release()
            raise

        with self._lock:
            self._pending.add(call_id)

    @override
    def on_lm_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None:
        """Give back the permit the call held."""
        with self._lock:
            held = call_id in self._held

            self._held.discard(call_id)

        if held and self.permits is not None:
            self.permits.release()

    def claim(self, call_id: str) -> None:
        """Hold the permit of a call whose request's start hooks have all run, so its end gives it back."""
        with self._lock:
            if call_id in self._pending:
                self._pending.discard(call_id)
                self._held.add(call_id)

    def abandon(self, call_id: str) -> None:
        """Give back the permit of a call a later start hook ended, on that call's own thread, as it ends."""
        with self._lock:
            pending = call_id in self._pending

            self._pending.discard(call_id)

        if pending and self.permits is not None:
            self.permits.release()

    def guarded(self, callback: object) -> "Guarded":
        """Give a host's own callback guarded, so a stop its start raises gives back the call's permit."""
        return callback if isinstance(callback, Guarded) else Guarded(callback, self)

    def _refuse(self, exchange: Exchange) -> None:
        if exchange.stopped():
            raise traffic.Halted


# Equal to the host's callback, so a host finds or removes its own by equality; only `is` tells them apart.
@dataclass(frozen=True, eq=False)
class Guarded:
    """A host's own callback, its every hook the host's, a start that raises past DSPy first giving back the permit."""

    host: object
    gate: Gate

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Run the host's start; what it raises past DSPy ends the call here, so the call's permit comes back first."""
        start = cast("BaseCallback", self.host).on_lm_start

        try:
            start(call_id=call_id, instance=instance, inputs=inputs)
        except BaseException as raised:
            # DSPy logs an Exception and makes the call (utils/callback.py:333-337); anything else ends it.
            if not isinstance(raised, Exception):
                self.gate.abandon(call_id)

            raise

    @override
    def __eq__(self, other: object) -> bool:
        """Equal the host's callback, and any guard of it."""
        return self.host == (other.host if isinstance(other, Guarded) else other)

    @override
    def __hash__(self) -> int:
        """Hash as the host's callback does."""
        return hash(self.host)

    # DSPy's warning for a failing hook names its callback (utils/callback.py:337), which reads as the host's.
    @override
    def __repr__(self) -> str:
        """Show as the host's callback does."""
        return repr(self.host)

    @override
    def __str__(self) -> str:
        """Read as the host's callback does."""
        return str(self.host)

    def __getattr__(self, name: str) -> object:
        """Give the host's own hook, any but a model call's start; no dunder, which copying looks up before host."""
        if name.startswith("__"):
            raise AttributeError(name)

        return getattr(self.host, name)
