"""Python's alive line, written while anything of Ruby's is open, so Ruby tells a long wait from a frozen process."""

import threading
from dataclasses import dataclass, field
from typing import Final, Protocol, Self

from dspy_rb.server.traffic import Traffic
from dspy_rb.wire import lines
from dspy_rb.wire.channel import Channel
from dspy_rb.wire.shapes import ALIVE_INTERVAL, Alive

LINE: Final = lines.line_or_raise(Alive())


class Calls(Protocol):
    """A request's model calls, as its recorder counts those still running."""

    def running(self) -> int:
        """Count the calls still running."""
        ...


@dataclass
class Pulse:
    """Writes the alive line each interval while a request is open or a model call runs; nothing while idle."""

    channel: Channel
    traffic: Traffic

    # Each request's calls by identity while one may run, a replied request's among them, whose progress Ruby waits for.
    _watched: dict[int, Calls] = field(init=False, default_factory=dict[int, Calls])
    _lock: threading.Lock = field(init=False, default_factory=threading.Lock)
    _stopped: threading.Event = field(init=False, default_factory=threading.Event)

    @classmethod
    def started(cls, channel: Channel, traffic: Traffic) -> Self:
        """Start writing on a daemon thread of its own, which never holds the interpreter's exit."""
        pulse = cls(channel, traffic)

        threading.Thread(target=pulse._beat, name="dspy_rb-pulse", daemon=True).start()

        return pulse

    def watch(self, calls: Calls) -> None:
        """Beat while any of `calls` runs."""
        with self._lock:
            self._watched[id(calls)] = calls

    def stop(self) -> None:
        """Write no more, at the end of Ruby's input."""
        self._stopped.set()

    def _beat(self) -> None:
        # Read at each wait, so a test can shorten the interval.
        while not self._stopped.wait(ALIVE_INTERVAL):
            if self._open():
                self.channel.write(LINE)

    def _open(self) -> bool:
        # Counted under the lock, so calls a start adds to as they are counted out are watched again after.
        with self._lock:
            for key, calls in list(self._watched.items()):
                if calls.running() == 0:
                    del self._watched[key]

            running = bool(self._watched)

        return running or self.traffic.busy()
