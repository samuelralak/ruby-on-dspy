"""The two pipes: whole lines, a stop from any thread, a gone reader, and a host's child ends."""

import os
import resource
import threading
import time
from collections.abc import Iterator

import pytest

from dspy_rb.wire.channel import Channel

# select() takes no file descriptor numbered past 1,023, and a busy host can hand one out.
PAST_SELECT = 1_100
LONG_LINE = 32_000_000

# Seconds a 32 MB line may take; read in pieces copied over and over, it took 3.4.
AT_LENGTH = 1


def feed(writer: int, data: bytes) -> threading.Thread:
    """Write `data` to `writer` from a thread of its own, then close it."""

    def write_all() -> None:
        view = memoryview(data)

        while view:
            view = view[os.write(writer, view[: 1 << 20]) :]

        os.close(writer)

    thread = threading.Thread(target=write_all, daemon=True)

    thread.start()
    return thread


@pytest.fixture
def pipes() -> Iterator[tuple[Channel, int, int]]:
    """Open a channel with Ruby's request writer and reply reader, closed at the end."""
    requests, writer = os.pipe()
    reader, replies = os.pipe()
    channel = Channel.opened(requests, replies)

    yield channel, writer, reader
    channel.close()


def test_lines_come_whole_however_the_pipe_splits_them_until_the_end_of_input(pipes: tuple[Channel, int, int]) -> None:
    """A line split across reads comes whole, and the end of input ends the lines."""
    channel, writer, _ = pipes

    os.write(writer, b'{"a": 1}\n{"b"')
    os.write(writer, b": 2}\n")
    os.close(writer)

    assert list(channel.lines()) == [b'{"a": 1}', b'{"b": 2}']


def test_lines_read_an_end_numbered_past_what_select_takes() -> None:
    """An end numbered past 1,023 is read as any other."""
    soft, hard = resource.getrlimit(resource.RLIMIT_NOFILE)
    requests, writer = os.pipe()
    reader, replies = os.pipe()

    resource.setrlimit(resource.RLIMIT_NOFILE, (max(soft, PAST_SELECT + 1), hard))

    try:
        channel = Channel.opened(os.dup2(requests, PAST_SELECT), replies)

        os.close(requests)
        feed(writer, b'{"a": 1}\n')

        assert list(channel.lines()) == [b'{"a": 1}']
        channel.close()
    finally:
        os.close(reader)
        resource.setrlimit(resource.RLIMIT_NOFILE, (soft, hard))


def test_a_line_of_many_megabytes_is_read_in_time_linear_in_its_length(pipes: tuple[Channel, int, int]) -> None:
    """A long line read in pieces is copied once, not once more for every piece."""
    channel, writer, _ = pipes
    started = time.monotonic()

    feed(writer, b"x" * LONG_LINE + b"\n")

    assert [len(line) for line in channel.lines()] == [LONG_LINE]
    assert time.monotonic() - started < AT_LENGTH


def test_stop_ends_the_reading_at_once_from_another_thread(pipes: tuple[Channel, int, int]) -> None:
    """stop() from another thread ends a reading that waits on an idle pipe."""
    channel, _, _ = pipes
    read: list[bytes] = []
    reading = threading.Thread(target=lambda: read.extend(channel.lines()), daemon=True)

    reading.start()

    channel.stop()
    reading.join(2)

    assert not reading.is_alive()
    assert read == []


def test_a_reply_to_a_ruby_that_has_gone_is_dropped(pipes: tuple[Channel, int, int]) -> None:
    """A reply to a closed reply pipe is dropped, since no one is left to read it."""
    channel, _, reader = pipes

    os.close(reader)

    channel.write('{"id": 1}')


def test_a_closed_channel_writes_nothing_and_stops_nothing(pipes: tuple[Channel, int, int]) -> None:
    """Once closed, a write and a stop do nothing, so no reply or wake can land in a file that took their numbers."""
    channel, writer, reader = pipes

    channel.close()
    channel.write('{"id": 1}')
    channel.stop()
    os.close(writer)

    assert os.read(reader, 100) == b""


def test_a_hosts_channel_names_the_childs_ends_and_closes_its_copies() -> None:
    """A host's channel names the child's ends in pass_fds and DSPY_RB_ATTACH, and closes its own copies."""
    channel = Channel.for_child()

    args = channel.child_args()
    reads, writes = args["pass_fds"]

    channel.close_child_ends()

    assert args["env"]["DSPY_RB_ATTACH"] == f"{reads},{writes}"

    for end in (reads, writes):
        with pytest.raises(OSError, match="Bad file descriptor"):
            os.fstat(end)

    channel.close()
