"""Python's alive line, written while anything of Ruby's is open, so Ruby tells a long wait from a frozen process."""

import threading
from dataclasses import dataclass, field
from typing import Final, Self

from dspy_rb.server.traffic import Traffic
from dspy_rb.wire import lines
from dspy_rb.wire.channel import Channel
from dspy_rb.wire.shapes import ALIVE_INTERVAL, Alive

LINE: Final = lines.line_or_raise(Alive())


@dataclass
class Pulse:
    """Writes the alive line each interval while a request is open or a model call runs; nothing while idle."""

    channel: Channel
    traffic: Traffic

    # The model calls running, a replied request's among them, whose progress Ruby still waits for.
    _running: int = field(init=False, default=0)
    _lock: threading.Lock = field(init=False, default_factory=threading.Lock)
    _stopped: threading.Event = field(init=False, default_factory=threading.Event)

    @classmethod
    def started(cls, channel: Channel, traffic: Traffic) -> Self:
        """Start writing on a daemon thread of its own, which never holds the interpreter's exit."""
        pulse = cls(channel, traffic)

        threading.Thread(target=pulse._beat, name="dspy_rb-pulse", daemon=True).start()

        return pulse

    def calling(self) -> None:
        """Count a model call that has started."""
        with self._lock:
            self._running += 1

    def called(self) -> None:
        """Count a model call that has ended."""
        with self._lock:
            self._running -= 1

    def stop(self) -> None:
        """Write no more, at the end of Ruby's input."""
        self._stopped.set()

    def _beat(self) -> None:
        # Read at each wait, so a test can shorten the interval.
        while not self._stopped.wait(ALIVE_INTERVAL):
            if self._open():
                self.channel.write(LINE)

    def _open(self) -> bool:
        with self._lock:
            running = self._running

        return running > 0 or self.traffic.busy()
