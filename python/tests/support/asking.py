"""Code run as a request's, its one callback answered by the stand-in Ruby peer."""

import threading
from collections.abc import Callable
from typing import Final

import dspy

from dspy_rb.server import traffic
from dspy_rb.server.ruby import Ruby
from dspy_rb.server.traffic import Exchange
from dspy_rb.wire.shapes import Callback, MetricCall, NextCall, ProgramCall, Raised, Returned, ToolCall
from tests.support.bounds import WAIT
from tests.support.peer import Peer

# The request whose code `asked` runs, which its callback names.
REQUEST: Final = 7


def asked(ruby: Ruby, peer: Peer, call: Callable[[], object], answer: Returned | Raised) -> tuple[Callback, object]:
    """Make `call` as REQUEST's code, Ruby answering `answer`: what Ruby was asked, and what it gave or raised."""
    outcome: list[object] = []

    def run() -> None:
        with dspy.context(**{traffic.KEY: Exchange(REQUEST)}):
            try:
                outcome.append(call())
            except BaseException as error:  # noqa: BLE001 - what the code raised is its outcome, whatever its class.
                outcome.append(error)

    thread = threading.Thread(target=run, daemon=True)

    thread.start()
    callback = peer.reply()

    assert isinstance(callback, MetricCall | ProgramCall | ToolCall | NextCall)

    ruby.deliver(callback.id, answer)
    thread.join(WAIT)

    return callback, outcome[0]
