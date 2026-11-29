"""The host's slots in attach mode: each held by a model call's frame and the frames its hooks open, one call out on it.

A frame opened in an open frame of its request joins that frame's slot; any other takes a free one. A call goes out on
its frame's slot once no other call is out on it, or on a free slot of the host's first, taken for that send alone. A
slot goes back once no frame holds it and no call is out on it. Every wait ends within the host's deadline.
"""

import asyncio
import threading
import time
from concurrent.futures import Future, ThreadPoolExecutor
from dataclasses import dataclass, field
from typing import Final, Self

# Threads for the async calls waiting at once, one each: a call queued behind a wait for another slot would not see its
# own slot come back.
WAITERS: Final = 256


class NoPermit(BaseException):
    """No slot came free within the host's deadline, so the call is never made; DSPy's handlers let it through."""


@dataclass(eq=False)
class Slot:
    """One of the host's slots in use: how many frames hold it, and whether a call is out on it."""

    holders: int = 1
    sending: bool = False


@dataclass(eq=False)
class Hold:
    """A frame's hold on a slot, from its open to its close."""

    slot: Slot
    open: bool = True


@dataclass
class Slots:
    """The host's slots for model calls, each waited for no longer than its deadline, so no wait lasts for good."""

    free: int
    deadline: float

    # An async call waits on a thread here, never on its loop nor on the loop's default executor, whose threads DSPy's
    # own steps of a call need (clients/base_lm.py:227, clients/execution.py:521, 537, 542).
    waiters: ThreadPoolExecutor

    # Guards the free count and every slot's holders, sending and holds, and wakes the waiters as any of them changes.
    _changed: threading.Condition = field(default_factory=threading.Condition)

    @classmethod
    def of(cls, count: int, deadline: float) -> Self:
        """Open `count` slots, each waited for at most `deadline` seconds."""
        return cls(count, deadline, ThreadPoolExecutor(WAITERS, thread_name_prefix="dspy_rb-slot"))

    def take(self) -> Hold:
        """Take a free slot for a frame, raising NoPermit once the deadline has passed with none free."""
        return Hold(self._waited(None))

    async def atake(self) -> Hold:
        """Take a free slot for a frame without blocking the loop; one won after the caller is cancelled goes back."""
        return Hold(await self._awaited(None))

    def join(self, hold: Hold) -> Hold | None:
        """Hold `hold`'s slot for one more frame, unless `hold` has been let go: a closed frame shares nothing."""
        with self._changed:
            if not hold.open:
                return None

            hold.slot.holders += 1

        return Hold(hold.slot)

    def leave(self, hold: Hold) -> None:
        """Let go of a frame's hold, its slot going back once no frame holds it and no call is out on it."""
        with self._changed:
            hold.open = False
            hold.slot.holders -= 1
            self._settled(hold.slot)

    def send(self, hold: Hold) -> Slot:
        """Wait to put a call out on `hold`'s slot, or on a free one first, raising NoPermit at the deadline."""
        return self._waited(hold.slot)

    async def asend(self, hold: Hold) -> Slot:
        """Wait to put a call out as `send` does, without blocking the loop; a slot won after a cancel goes back."""
        return await self._awaited(hold.slot)

    def sent(self, out: Slot) -> None:
        """End the send on `out`: its slot free for another call's send, or given back if taken for this one alone."""
        with self._changed:
            out.sending = False
            self._settled(out)

    def _waited(self, own: Slot | None) -> Slot:
        # Claimed at once when it can be, the wait set up only when it cannot.
        with self._changed:
            won = self._claimed(own) or self._changed.wait_for(lambda: self._claimed(own), self.deadline)

        if won is None:
            raise NoPermit(self._refusal())

        return won

    async def _awaited(self, own: Slot | None) -> Slot:
        with self._changed:
            won = self._claimed(own)

        if won is not None:
            return won

        # Counted from this first wait, so one queued for a thread waits no longer.
        waiting = self.waiters.submit(self._wait, own, time.monotonic() + self.deadline)

        try:
            won = await asyncio.wrap_future(waiting)
        except BaseException:
            waiting.add_done_callback(self._returned)
            raise

        if won is None:
            raise NoPermit(self._refusal())

        return won

    def _wait(self, own: Slot | None, ends: float) -> Slot | None:
        with self._changed:
            return self._changed.wait_for(lambda: self._claimed(own), max(0.0, ends - time.monotonic()))

    def _claimed(self, own: Slot | None) -> Slot | None:
        # Under the condition: a send's own slot once no call is out on it, while a frame holds it (a cancelled waiter's
        # may have gone back), else a free one; without `own`, a frame's.
        if own is not None and own.holders > 0 and not own.sending:
            own.sending = True

            return own

        if self.free == 0:
            return None

        self.free -= 1

        return Slot() if own is None else Slot(holders=0, sending=True)

    def _returned(self, waiting: Future[Slot | None]) -> None:
        won = None if waiting.cancelled() or waiting.exception() is not None else waiting.result()

        if won is None:
            return

        # What a send won is out on it; what a frame won is held by it alone.
        with self._changed:
            if won.sending:
                won.sending = False
            else:
                won.holders -= 1

            self._settled(won)

    def _settled(self, slot: Slot) -> None:
        # Under the condition.
        if slot.holders == 0 and not slot.sending:
            self.free += 1

        self._changed.notify_all()

    def _refusal(self) -> str:
        return (
            f"no permit for a model call came free within the host's deadline of {self.deadline:g} s: every permit "
            "was busy that long"
        )
