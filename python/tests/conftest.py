"""The tests' fixtures: a stand-in Ruby peer, and a server's reading thread joined at the end."""

import threading
from collections.abc import Callable, Iterator

import pytest

from tests.support import Peer

type Start = Callable[[Callable[[], None]], threading.Thread]


@pytest.fixture
def peer() -> Iterator[Peer]:
    """Give a stand-in Ruby peer, its request end closed at the end."""
    peer = Peer()

    yield peer
    peer.end()


@pytest.fixture
def running(peer: Peer) -> Iterator[Start]:
    """Start a server's run on its own thread, as the reading thread of a real one, and join it at the end."""
    threads: list[threading.Thread] = []

    def start(run: Callable[[], None]) -> threading.Thread:
        thread = threading.Thread(target=run, daemon=True)

        thread.start()
        threads.append(thread)
        return thread

    yield start
    peer.end()

    for thread in threads:
        thread.join(5)

    peer.channel.close()
