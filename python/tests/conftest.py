"""The tests' fixtures: a stand-in Ruby peer, a server on its own thread ended within a bound, its stand-in LMs."""

import atexit
import os
import shutil
import tempfile

# Before DSPy is imported, which opens its disk cache (dspy/utils/caching.py:5-16); each child Python inherits it.
os.environ["DSPY_CACHEDIR"] = tempfile.mkdtemp(prefix="ruby-on-dspy-tests-")

import threading
from collections.abc import Iterator

import dspy
import pytest

from dspy_rb.server import build
from dspy_rb.server.ruby import Ruby
from dspy_rb.server.serve import Server
from dspy_rb.server.traffic import Traffic
from dspy_rb.wire.shapes import LM
from tests.support.bounds import WAIT
from tests.support.engine import Lms
from tests.support.peer import Peer, Start, shut, unserved

atexit.register(shutil.rmtree, os.environ["DSPY_CACHEDIR"], ignore_errors=True)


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
    peer = Peer.opened()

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
def configured() -> Iterator[None]:
    """Clear what a test configured in DSPy, after it."""
    yield
    dspy.configure(lm=None, adapter=None, callbacks=[])


@pytest.fixture
def lms(monkeypatch: pytest.MonkeyPatch) -> Lms:
    """Have each server build the LMs a test gives, by the model a description names, in place of DSPy's own."""

    def served(**lms: dspy.BaseLM) -> None:
        def built(description: LM) -> dspy.BaseLM:
            return lms[description.model]

        monkeypatch.setattr(build, "lm", built)

    return served
