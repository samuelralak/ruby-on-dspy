"""The two pipes: whole lines, a stop from any thread, a gone reader, and a host's child ends."""

import os
import threading
from collections.abc import Iterator

import pytest

from dspy_rb.wire.channel import Channel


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
