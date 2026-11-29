"""A stand-in Ruby peer on a server's channel, a server's start on its own thread, and its pool ended within a bound."""

import json
import os
import queue
import threading
import time
from collections.abc import Callable
from typing import TextIO

from dspy_rb.server.serve import Server
from dspy_rb.server.traffic import Exchange
from dspy_rb.values import Malformed
from dspy_rb.wire import lines
from dspy_rb.wire.channel import Channel
from dspy_rb.wire.shapes import Alive, Call, Callback, JsonValue, Pooled, Progress, Reply
from tests.support.bounds import WAIT

# Python's lines a test reads: any but its alive lines, which the peer counts apart.
type Heard = Reply | Progress | Callback

# What the `running` fixture gives: start a server's run on a thread of its own, ended within a bound after the test.
type Start = Callable[[Server], threading.Thread]


class Peer:
    """Ruby's side of a channel: its lines out, Python's lines in on a thread of their own, each read back checked."""

    def __init__(self) -> None:
        """Open the two pipes and the server's channel on their other ends, and start reading Python's lines."""
        requests, writer = os.pipe()
        reader, replies = os.pipe()

        self.channel = Channel.opened(requests, replies)
        self.progress: list[Progress] = []

        # Python's alive lines, counted apart from the lines a test reads.
        self.alive = 0
        self._writer = os.fdopen(writer, "w", encoding="utf-8")
        self._lines: queue.Queue[str | None] = queue.Queue()

        threading.Thread(target=self._read, args=(os.fdopen(reader, "r", encoding="utf-8"),), daemon=True).start()

    def send(self, line: str) -> None:
        """Write one request line."""
        self._writer.write(line + "\n")
        self._writer.flush()

    def send_json(self, request: dict[str, JsonValue]) -> None:
        """Write `request` as its line."""
        self.send(json.dumps(request))

    def ask(self, request: dict[str, JsonValue]) -> Heard:
        """Write `request` and read the next line that is no model call."""
        self.send_json(request)
        return self.reply()

    def line(self, seconds: float = WAIT) -> Heard | None:
        """Read Python's next line, or None at the end of its output; a test fails rather than waits for good."""
        try:
            read = self._lines.get(timeout=seconds)
        except queue.Empty:
            message = f"Python wrote no line within {seconds} s"

            raise TimeoutError(message) from None

        if read is None:
            return None

        parsed = lines.read(read, "from_python")

        assert not isinstance(parsed, Malformed), parsed.reply.reason
        assert not isinstance(parsed, Alive)

        return parsed

    def made(self, seconds: float = WAIT) -> Call:
        """Read Python's next line, which must be a model call it recorded, and give the call."""
        read = self.line(seconds)

        assert isinstance(read, Progress), read
        assert read.call is not None, read

        return read.call

    def reply(self) -> Heard:
        """Read Python's next line that is no model call, keeping the model calls before it."""
        read = self.reply_within(WAIT)

        if read is None:
            message = f"Python wrote no reply within {WAIT} s"

            raise TimeoutError(message)

        return read

    def reply_within(self, seconds: float) -> Heard | None:
        """Read the next line that is no model call, or None when none comes within `seconds`."""
        try:
            while isinstance(read := self.line(seconds), Progress):
                self.progress.append(read)
        except TimeoutError:
            return None

        return read

    def calls(self, request: int) -> list[Call]:
        """Give the model calls Python wrote for `request` so far."""
        return [each.call for each in self.progress if each.id == request and each.call is not None]

    def rest(self) -> list[Heard]:
        """Read every line left that is no model call, until the server closes its end."""
        read: list[Heard] = []

        while (each := self.line()) is not None:
            read.append(each)

        self.progress.extend(each for each in read if isinstance(each, Progress))

        return [each for each in read if not isinstance(each, Progress)]

    def _read(self, reader: TextIO) -> None:
        with reader:
            for line in reader:
                if isinstance(lines.read(line, "from_python"), Alive):
                    self.alive += 1
                else:
                    self._lines.put(line)

        self._lines.put(None)

    def end(self) -> None:
        """Close Ruby's request end: the server reads the end of its input."""
        if not self._writer.closed:
            self._writer.close()


def unserved(request: Pooled, exchange: Exchange) -> None:
    """Serve no nested request, for a test that makes none."""
    del request, exchange


def shut(server: Server) -> None:
    """End a server's pool within a bound: what a failing test left waiting is woken, and nothing queued starts."""
    draining = threading.Thread(target=server.drain, kwargs={"cancel": True}, daemon=True)
    ends = time.monotonic() + WAIT

    server.ruby.lose()
    draining.start()

    while draining.is_alive() and time.monotonic() < ends:
        # A slot never given back would keep a pool thread waiting for good.
        if server.slots is not None:
            server.slots.give()

        draining.join(0.01)

    assert not draining.is_alive(), f"the server's pool did not end within {WAIT} s"
