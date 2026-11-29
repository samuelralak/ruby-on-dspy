"""The tests' fixtures: a stand-in Ruby peer, a server on its own thread ended within a bound, a host's set-up."""

import atexit
import os
import shutil
import tempfile

# DSPy opens its disk cache as it is imported (dspy/utils/caching.py:5-16), so the tests name one of their own, which
# each Python they start inherits, before pytest imports any test, or DSPy below.
os.environ["DSPY_CACHEDIR"] = tempfile.mkdtemp(prefix="dspy-rb-tests-")

import threading
from collections.abc import Callable, Iterator

import dspy
import pytest

from dspy_rb.server.ruby import Ruby
from dspy_rb.server.serve import Server
from dspy_rb.server.traffic import Traffic
from tests.support.bounds import WAIT
from tests.support.peer import Peer, shut, unserved

atexit.register(shutil.rmtree, os.environ["DSPY_CACHEDIR"], ignore_errors=True)

type Start = Callable[[Server], threading.Thread]


@pytest.fixture(autouse=True, scope="session")
def hugging_face(tmp_path_factory: pytest.TempPathFactory) -> Iterator[None]:
    """Keep Hugging Face's datasets offline, to a cache of the run's own, set before the first test imports it."""
    with pytest.MonkeyPatch.context() as patched:
        patched.setenv("HF_HOME", str(tmp_path_factory.mktemp("huggingface")))
        patched.setenv("HF_HUB_OFFLINE", "1")
        patched.setenv("HF_DATASETS_DISABLE_PROGRESS_BARS", "1")
        yield


@pytest.fixture
def peer() -> Iterator[Peer]:
    """Give a stand-in Ruby peer, its request end closed at the end."""
    peer = Peer()

    yield peer
    peer.end()


@pytest.fixture
def ruby(peer: Peer) -> Ruby:
    """Give the Ruby side on the peer's channel, for code that calls back."""
    return Ruby(peer.channel, Traffic(), serve=unserved)


@pytest.fixture
def running(peer: Peer) -> Iterator[Start]:
    """Start a server's run on its own thread, as the reading thread of a real one, and end it within a bound."""
    started: list[tuple[Server, threading.Thread]] = []

    def start(server: Server) -> threading.Thread:
        thread = threading.Thread(target=server.run, daemon=True)

        thread.start()
        started.append((server, thread))
        return thread

    yield start
    peer.end()

    for server, thread in started:
        thread.join(WAIT)
        shut(server)

    peer.channel.close()


@pytest.fixture
def host_config() -> Iterator[None]:
    """Clear what a test configured as a host, after it."""
    yield
    dspy.configure(lm=None, adapter=None, callbacks=[])
