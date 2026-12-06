"""Each Ruby request as it is served, the request whose callback it serves, and the settings key that carries it."""

from __future__ import annotations

import threading
from dataclasses import dataclass, field
from typing import Final

import dspy

from dspy_rb.wire.shapes import CallRequest, Evaluate, Request

# dspy.context keeps any key and reaches DSPy's workers (utils/parallelizer.py:150-155), where a contextvar would not.
KEY: Final = "dspy_rb"


# Predictors whose calls go by a component of their own, each with it, as the judges of one of DSPy's metrics do.
type Judges = tuple[tuple[dspy.Predict, str], ...]


class Halted(BaseException):
    """The request was cancelled or has answered, up its chain: nothing more starts for it, and it answers cancelled."""


@dataclass(eq=False)
class Exchange:
    """One Ruby request being served: its id, its component, and the exchange it was made within, if any."""

    request: int
    component: str | None = None
    parent: Exchange | None = None
    cancelled: bool = False

    # Set before its reply is written: from then on nothing more starts for it, nor for what it was made within.
    finished: bool = False

    named: Judges = ()

    # The program copy whose callback it was made within, whose own parts serve its calls.
    program: dspy.Module | None = None

    # A call's inputs as DSPy holds them, which a Ruby callback's answer refills.
    inputs: dict[str, object] = field(default_factory=dict[str, object])

    # The calls' inputs of the callback it was made within, where its own callbacks keep theirs, as DSPy's trace does.
    held: dict[int, dict[str, object]] | None = None

    def component_of(self, leaf: dspy.Predict | None) -> str | None:
        """Give the component a call `leaf` makes goes by: its own when named apart, else its request's."""
        return next((name for each, name in self.named if each is leaf), self.component)

    def stopped(self) -> bool:
        """Whether this request, or one it was made within, was cancelled or has answered."""
        return self.cancelled or self.finished or (self.parent is not None and self.parent.stopped())


def current() -> Exchange | None:
    """Give the exchange of the request whose DSPy code runs on this thread, if any."""
    exchange = dspy.settings.get(KEY)

    return exchange if isinstance(exchange, Exchange) else None


@dataclass
class Traffic:
    """The exchanges being served, by their Ruby request's id, for a cancel to find."""

    _open: dict[int, Exchange] = field(init=False, default_factory=dict[int, Exchange])
    _lock: threading.Lock = field(init=False, default_factory=threading.Lock)

    def open(self, request: Request, parent: Exchange | None = None, program: dspy.Module | None = None) -> Exchange:
        """Open `request`'s exchange as its line is read, so a cancel read after it always finds it."""
        component = request.component if isinstance(request, CallRequest | Evaluate) else None
        exchange = Exchange(request.id, component, parent, program=program)

        with self._lock:
            self._open[request.id] = exchange

        return exchange

    def busy(self) -> bool:
        """Whether any request is open."""
        with self._lock:
            return bool(self._open)

    def finish(self, exchange: Exchange) -> None:
        """Mark `exchange` answered, before its reply is written."""
        exchange.finished = True

        with self._lock:
            self._open.pop(exchange.request, None)

    def cancel(self, request: int) -> None:
        """Mark the exchange of `request` cancelled; one already answered has nothing left to stop."""
        with self._lock:
            exchange = self._open.get(request)

        if exchange is not None:
            exchange.cancelled = True
