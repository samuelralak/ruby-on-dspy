"""Ruby as DSPy's code calls back to it: each callback asked by an id of Python's, its thread waiting meanwhile."""

import itertools
import queue
import threading
from collections.abc import Callable, Iterator
from dataclasses import dataclass, field
from typing import Final, Self

import dspy

from dspy_rb.server import conversion, traffic
from dspy_rb.server.traffic import Exchange, Halted, Traffic
from dspy_rb.values import Broken, Gone, Wake
from dspy_rb.wire import lines
from dspy_rb.wire.channel import Channel
from dspy_rb.wire.shapes import Callback, Pooled, Raised, Refused, Returned, RubyFailure

type Make = Callable[[int, int], Callback]

# Serves a nested request on the waiting thread, giving the exception it raised, if any.
type Serve = Callable[[Pooled, Exchange], BaseException | None]


class RubyError(Exception):
    """An exception a Ruby callback raised, which DSPy treats as it treats a Python callable's own."""


class RubyAbort(BaseException):
    """A Ruby callback raised what ends its request (a signal, an exit), so it escapes DSPy's handlers."""


class Lost(BaseException):
    """Ruby's requests ended, so no callback will be answered."""


WAKE: Final = Wake()
GONE: Final = Gone()


@dataclass(frozen=True)
class _Nested:
    """A request made within a callback, with the exchange opened for it as its line was read."""

    request: Pooled
    exchange: Exchange


type Inbound = Returned | Raised | _Nested | Wake | Gone | Broken


@dataclass
class _Waiter:
    """The thread waiting on one callback: its exchange, what Ruby sends it, and its nested requests' exceptions."""

    exchange: Exchange

    # The program copy whose forward asked, whose own parts serve the calls made within it.
    program: dspy.Module | None = None
    inbox: queue.SimpleQueue[Inbound] = field(default_factory=queue.SimpleQueue[Inbound])
    kept: dict[int, BaseException] = field(default_factory=dict[int, BaseException])

    # The inputs of each call made within it, by its request's id, as DSPy's trace holds them.
    inputs: dict[int, dict[str, object]] = field(default_factory=dict[int, dict[str, object]])


@dataclass
class Ruby:
    """Asks Ruby on the thread whose DSPy code calls back, and delivers what Ruby sends to that thread."""

    channel: Channel
    traffic: Traffic
    serve: Serve
    _waiting: dict[int, _Waiter] = field(init=False, default_factory=dict[int, _Waiter])
    _ids: Iterator[int] = field(init=False, default_factory=lambda: itertools.count(1))
    _lock: threading.Lock = field(init=False, default_factory=threading.Lock)
    _lost: bool = field(init=False, default=False)

    def ask(self, make: Make, program: dspy.Module | None = None) -> Returned | BaseException:
        """Write the callback `make` builds from its id and request, and wait: the answer, or what to raise."""
        exchange = traffic.current()

        if exchange is None:
            message = "a callback is asked only while a request is served"

            raise RuntimeError(message)

        # Once a request has answered or been cancelled, none of its leftover threads reaches Ruby.
        if exchange.stopped():
            return Halted()

        with self._lock:
            if self._lost:
                return Lost()

            callback = next(self._ids)
            waiter = _Waiter(exchange, program, inputs={} if exchange.held is None else exchange.held)

            self._waiting[callback] = waiter

        try:
            # Again once registered: a cancel read before then woke no waiter of this callback.
            if exchange.stopped():
                return Halted()

            self.channel.write(lines.line_or_raise(make(callback, exchange.request)))

            return self._wait(waiter)
        finally:
            self._leave(callback, waiter)

    # Shared, as a function is: DSPy's optimizers deep-copy a program (primitives/base_module.py:111-155).
    def __deepcopy__(self, memo: dict[int, object]) -> Self:
        """Give itself, so every copy of a program asks the one Ruby side."""
        del memo

        return self

    def deliver(self, callback: int, message: Returned | Raised) -> bool:
        """Give Ruby's answer to the thread waiting on `callback`; whether one waits."""
        return self._put(callback, lambda _: message)

    def nest(self, callback: int, request: Pooled) -> bool:
        """Give a request made within `callback`, its exchange opened now, to the thread waiting; whether one waits."""
        return self._put(
            callback,
            lambda waiter: _Nested(request, self.traffic.open(request, waiter.exchange, waiter.program)),
        )

    def fail(self, callback: int, reason: str) -> None:
        """End the wait on `callback`, whose answer could not be read."""
        self._put(callback, lambda _: Broken(reason))

    def wake(self) -> None:
        """Have every waiting thread look at its exchange again, after a cancel."""
        self._each(WAKE)

    def lose(self) -> None:
        """Wake every waiting thread with Lost, at the end of Ruby's input; no reply follows."""
        with self._lock:
            self._lost = True

        self._each(GONE)

    # Under the lock, which a waiter takes to leave, so nothing reaches an inbox no thread reads any more.
    def _put(self, callback: int, message: Callable[[_Waiter], Inbound]) -> bool:
        with self._lock:
            waiter = self._waiting.get(callback)

            if waiter is not None:
                waiter.inbox.put(message(waiter))

        return waiter is not None

    def _each(self, message: Wake | Gone) -> None:
        with self._lock:
            for waiter in self._waiting.values():
                waiter.inbox.put(message)

    def _wait(self, waiter: _Waiter) -> Returned | BaseException:
        while True:
            message = waiter.inbox.get()

            # Refilled before DSPy reads its trace, which holds each call's own inputs (dspy/predict/predict.py:251).
            match message:
                case Returned(ended=ended):
                    conversion.refill(waiter.inputs, ended)
                    return message
                case Raised(error=error, ended=ended):
                    conversion.refill(waiter.inputs, ended)
                    return self._raised(waiter, error)
                case Wake():
                    if waiter.exchange.stopped():
                        return Halted()
                case Gone():
                    return Lost()
                case Broken(reason=reason):
                    return RubyAbort(reason)
                case _Nested(request=request, exchange=exchange):
                    exchange.held = waiter.inputs

                    # Served here, where DSPy's context and trace for this request already are.
                    raised = self.serve(request, exchange)

                    waiter.inputs[request.id] = exchange.inputs

                    if raised is not None:
                        waiter.kept[request.id] = raised

    def _raised(self, waiter: _Waiter, error: RubyFailure) -> BaseException:
        if waiter.exchange.stopped():
            return Halted()

        # The very exception a nested request raised here, so DSPy's own handlers see their own class.
        kept = None if error.of is None else waiter.kept.get(error.of)

        if kept is not None:
            return kept

        described = f"{error.ruby_class}: {error.message}"

        return RubyAbort(described) if error.fatal else RubyError(described)

    def _leave(self, callback: int, waiter: _Waiter) -> None:
        with self._lock:
            del self._waiting[callback]

        # A nested request that arrived as the wait ended gets a reply, so its Ruby caller never waits it out.
        while not waiter.inbox.empty():
            message = waiter.inbox.get()

            if isinstance(message, _Nested):
                reason = f"callback {callback} is no longer waiting"

                self.traffic.finish(message.exchange)
                self.channel.write(lines.line_or_raise(Refused(id=message.request.id, reason=reason)))
