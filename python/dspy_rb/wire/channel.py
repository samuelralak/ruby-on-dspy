"""The two pipes between this server and one Ruby process: request lines in on one, reply lines out on the other."""

import contextlib
import os
import selectors
import threading
from collections.abc import Iterator
from dataclasses import dataclass, field
from io import FileIO
from typing import Final, Self, TextIO

from dspy_rb.wire.shapes import REPLIES_FD, REQUESTS_FD

READ_SIZE: Final = 65_536


@dataclass
class Channel:
    """One Ruby process's two pipes, and a way to stop reading them from any thread."""

    requests: FileIO
    replies: TextIO
    _lock: threading.Lock = field(init=False, default_factory=threading.Lock)
    _wake_pipe: tuple[int, int] = field(init=False, default_factory=os.pipe)

    # Once closed, its numbers may belong to files opened since, so nothing writes to them.
    _closed: bool = field(init=False, default=False)

    @classmethod
    def opened(cls, requests: int, replies: int) -> Self:
        """Open a channel reading requests from the `requests` end and writing replies to the `replies` end."""
        return cls(os.fdopen(requests, "rb", buffering=0), os.fdopen(replies, "w", encoding="utf-8"))

    @classmethod
    def spawned(cls) -> Self:
        """Open the two ends a spawning Ruby passed, made blocking."""
        os.set_blocking(REQUESTS_FD, True)
        os.set_blocking(REPLIES_FD, True)

        return cls.opened(REQUESTS_FD, REPLIES_FD)

    def lines(self) -> Iterator[bytes]:
        """Each request line, until the end of input or until stop() is called."""
        pending = bytearray()
        wake, _ = self._wake_pipe

        # A selector, since select() takes no end numbered past 1,023.
        with selectors.DefaultSelector() as selector:
            selector.register(self.requests.fileno(), selectors.EVENT_READ)
            selector.register(wake, selectors.EVENT_READ)

            while all(key.fd != wake for key, _ in selector.select()):
                chunk = self.requests.read(READ_SIZE)

                if not chunk:
                    return

                read = len(pending)
                pending += chunk

                # Only the new piece can end a line, so each byte is searched and copied once.
                end = pending.find(b"\n", read)

                if end >= 0:
                    last = pending.rfind(b"\n")

                    yield from bytes(pending[:last]).split(b"\n")

                    del pending[: last + 1]

    def stop(self) -> None:
        """End lines() at once, whichever thread it is reading on; a closed channel has nothing to end."""
        _, waker = self._wake_pipe

        with self._lock:
            if not self._closed:
                os.write(waker, b"\n")

    def write(self, line: str) -> None:
        """Write one reply line, whole, whichever thread it comes from."""
        with self._lock:
            if self._closed:
                return

            try:
                self.replies.write(line + "\n")
                self.replies.flush()
            except BrokenPipeError:
                # Ruby has gone, so the reply has no reader.
                return

    def close(self) -> None:
        """Close both pipes and the wake pipe, once."""
        with self._lock:
            if self._closed:
                return

            self._closed = True

        # A reply left unsent because Ruby has gone has no reader either.
        with contextlib.suppress(BrokenPipeError):
            self.replies.close()

        self.requests.close()

        for end in self._wake_pipe:
            os.close(end)
