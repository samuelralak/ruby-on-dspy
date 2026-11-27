"""The first callback of every request's model calls: none starts once its request, up the chain, has stopped."""

import threading
from dataclasses import dataclass
from typing import override

import dspy
from dspy.utils.callback import BaseCallback

from dspy_rb.server import traffic
from dspy_rb.server.ruby import Cancelled


@dataclass
class Gate(BaseCallback):
    """Refuses a model call whose request, or one it was made within, was cancelled or has answered."""

    # In attach mode, one permit for each model call in flight, at most the host's threads; the recorder holds them.
    permits: threading.Semaphore | None = None

    # First, since DSPy runs start hooks before its try (utils/callback.py:406-414): a later hook's start would be left
    # without an end. Cancelled is a BaseException, which DSPy's start hooks do not catch (utils/callback.py:336).
    @override
    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Raise Cancelled before the call is sent, when its request has stopped."""
        exchange = traffic.current()

        if exchange is not None and exchange.stopped():
            raise Cancelled
