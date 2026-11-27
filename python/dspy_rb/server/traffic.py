"""Each Ruby request as it is served, the request whose callback it serves, and the settings key that carries it."""

from __future__ import annotations

import threading
from dataclasses import dataclass, field
from typing import Final

import dspy

# dspy.context keeps any key (dsp/utils/settings.py:254-256), and ParallelExecutor copies it into each worker by
# reference (utils/parallelizer.py:150-155), where a contextvar would not reach.
KEY: Final = "dspy_rb"


@dataclass(eq=False)
class Exchange:
    """One Ruby request being served: its id, its component, and the exchange it was made within, if any."""

    request: int
    component: str | None = None
    parent: Exchange | None = None
    cancelled: bool = False

    # Set before its reply is written: from then on nothing more starts for it, nor for what it was made within.
    finished: bool = False

    # Predictors whose calls go by a component of their own, as the judges of one of DSPy's metrics do.
    named: tuple[tuple[dspy.Predict, str], ...] = ()

    def component_of(self, leaf: dspy.Predict) -> str | None:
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

    def open(self, request: int, component: str | None, parent: Exchange | None) -> Exchange:
        """Start serving `request`, made within `parent`'s callback when it has one."""
        exchange = Exchange(request, component, parent)

        with self._lock:
            self._open[request] = exchange

        return exchange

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
