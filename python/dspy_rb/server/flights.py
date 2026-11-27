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
class Flight:
    """One Ruby request being served: its id, its component, and the flight it was made within, if any."""

    request: int
    component: str | None = None
    parent: Flight | None = None
    cancelled: bool = False

    # Set before its reply is written: from then on nothing more starts for it, nor for what it was made within.
    finished: bool = False

    def stopped(self) -> bool:
        """Whether this request, or one it was made within, was cancelled or has answered."""
        return self.cancelled or self.finished or (self.parent is not None and self.parent.stopped())


def current() -> Flight | None:
    """Give the flight of the request whose DSPy code runs on this thread, if any."""
    flight = dspy.settings.get(KEY)

    return flight if isinstance(flight, Flight) else None


@dataclass
class Flights:
    """The flights being served, by their Ruby request's id, for a cancel to find."""

    _open: dict[int, Flight] = field(init=False, default_factory=dict[int, Flight])
    _lock: threading.Lock = field(init=False, default_factory=threading.Lock)

    def open(self, request: int, component: str | None, parent: Flight | None) -> Flight:
        """Start serving `request`, made within `parent`'s callback when it has one."""
        flight = Flight(request, component, parent)

        with self._lock:
            self._open[request] = flight

        return flight

    def finish(self, flight: Flight) -> None:
        """Mark `flight` answered, before its reply is written."""
        flight.finished = True

        with self._lock:
            self._open.pop(flight.request, None)

    def cancel(self, request: int) -> None:
        """Mark the flight of `request` cancelled; one already answered has nothing left to stop."""
        with self._lock:
            flight = self._open.get(request)

        if flight is not None:
            flight.cancelled = True
