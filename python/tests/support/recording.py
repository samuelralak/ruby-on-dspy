"""A request's recorder driven without a server: its DSPy code run as the request's, and its reply, as the server's."""

from collections.abc import Generator
from contextlib import contextmanager

import dspy

from dspy_rb.server import calls, facts, traffic
from dspy_rb.server.slots import Slots
from dspy_rb.server.traffic import Exchange, Traffic
from tests.support.peer import Peer


def recorder(peer: Peer, request: int, slots: Slots | None = None) -> facts.Recorder:
    """Give the recorder of request `request` on the peer's channel, with any host's slots, DSPy's seams wrapped."""
    calls.install()

    return facts.Recorder(peer.channel, Exchange(request), slots=slots)


@contextmanager
def serving(recorded: facts.Recorder) -> Generator[None]:
    """Run DSPy code within as `recorded`'s request, as the server's context for it does."""
    with dspy.context(**{traffic.KEY: recorded.exchange, calls.KEY: recorded}):
        yield


def replied(recorded: facts.Recorder) -> tuple[int, int]:
    """Answer `recorded`'s request as the server does, giving its reply's counts: unrecorded, then running."""
    Traffic().finish(recorded.exchange)

    with recorded.settled() as counts:
        return counts
