"""The host's slots in attach mode: one for each model call in flight, at most its threads, each waited for briefly."""

import asyncio
import threading
import time
from concurrent.futures import Future, ThreadPoolExecutor
from dataclasses import dataclass
from typing import Self


class NoPermit(BaseException):
    """No slot came free within the host's deadline, so the call is never made; DSPy's handlers let it through."""


@dataclass
class Slots:
    """The host's slots for model calls, each waited for no longer than its deadline, so no wait lasts for good."""

    free: threading.Semaphore
    deadline: float

    # An async call waits on a thread here, never on its loop nor on the loop's default executor, whose threads DSPy's
    # own steps of a call need (clients/base_lm.py:227, clients/execution.py:521, 537, 542): one thread a slot.
    waiters: ThreadPoolExecutor

    @classmethod
    def of(cls, count: int, deadline: float) -> Self:
        """Open `count` slots, each waited for at most `deadline` seconds."""
        return cls(threading.Semaphore(count), deadline, ThreadPoolExecutor(count, thread_name_prefix="dspy_rb-slot"))

    def take(self) -> None:
        """Take a slot, raising NoPermit once the deadline has passed with none free."""
        if not self.free.acquire(timeout=self.deadline):
            raise NoPermit(self._refusal())

    async def atake(self) -> None:
        """Take a slot without blocking the loop; a slot won after the caller is cancelled goes straight back."""
        if self.free.acquire(blocking=False):
            return

        waiting = self.waiters.submit(self._wait, time.monotonic() + self.deadline)

        try:
            won = await asyncio.wrap_future(waiting)
        except BaseException:
            waiting.add_done_callback(self._returned)
            raise

        if not won:
            raise NoPermit(self._refusal())

    def give(self) -> None:
        """Give a slot back."""
        self.free.release()

    def _wait(self, ends: float) -> bool:
        # Counted from the call's first wait, so one queued behind other waiters waits no longer.
        return self.free.acquire(timeout=max(0.0, ends - time.monotonic()))

    def _returned(self, waiting: Future[bool]) -> None:
        if not waiting.cancelled() and waiting.exception() is None and waiting.result():
            self.give()

    def _refusal(self) -> str:
        return (
            f"no permit for a model call came free within the host's deadline of {self.deadline:g} s: every permit "
            "was busy that long"
        )
