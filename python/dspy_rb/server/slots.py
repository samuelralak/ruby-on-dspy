"""The host's slots in attach mode: each held by a model call's frame, which lends its turn on it one call at a time.

A frame's turn on its slot is with at most one call at a time: one made in its hooks, for that call's whole life, or
its own send. A call made in a frame's hooks takes that turn while the frame is open and the turn is not lent;
otherwise it waits for the turn or a free slot of the host's, whichever comes first, and on a free one is a frame of its
own. A frame gives the turn back to the frame it was made in once it has closed with nothing it lent its own turn to
still out. A slot goes back once no frame holds it. Each wait ends within the host's deadline.
"""

import asyncio
import contextlib
import threading
import time
from collections.abc import Callable
from dataclasses import dataclass, field


class NoPermit(BaseException):
    """No slot came free within the host's deadline, so the call is never made; DSPy's handlers let it through."""


@dataclass(eq=False)
class Slot:
    """One of the host's slots in use, by how many frames hold it."""

    holders: int = 1


@dataclass(eq=False)
class Hold:
    """A frame's hold on a slot and its turn on it, from its open to its close."""

    slot: Slot

    # The hold whose turn it took, which it gives back; None for a slot of its own.
    lender: "Hold | None" = None
    open: bool = True

    # Its turn lent out: to a call made in its hooks, or to its own send.
    lent: bool = False


type Claim = Callable[[], Hold | None]


@dataclass
class Slots:
    """The host's slots for model calls, each waited for no longer than its deadline, so no wait lasts for good."""

    free: int
    deadline: float

    # Guards the free count and every hold; reentrant, as the collector may close a frame inside a slot operation.
    _lock: threading.RLock = field(default_factory=threading.RLock)

    # Each sync call waiting, by a lock held until a release lets it go.
    _sleeping: list[threading.Lock] = field(default_factory=list[threading.Lock])

    # Each async call waiting, by a future of its own loop that a release resolves: it waits on that loop, taking no
    # thread, and off the loop's default executor, whose threads DSPy's own steps of a call need
    # (clients/base_lm.py:227, clients/execution.py:521, 537, 542).
    _parked: dict[asyncio.Future[None], asyncio.AbstractEventLoop] = field(
        default_factory=dict[asyncio.Future[None], asyncio.AbstractEventLoop],
    )

    def take(self, maker: Hold | None) -> Hold:
        """Hold a slot for a frame: the turn of `maker`, the frame it was made in, or a free one; else NoPermit."""
        return self._waited(lambda: self._framed(maker))

    async def atake(self, maker: Hold | None) -> Hold:
        """Hold a slot for a frame as `take` does, without blocking the loop; a waiter cancelled takes none."""
        return await self._awaited(lambda: self._framed(maker))

    def leave(self, hold: Hold) -> None:
        """Close a frame's hold: its turn back to its lender unless still lent, its slot back once no frame holds it."""
        with self._lock:
            hold.open = False
            hold.slot.holders -= 1

            if not hold.lent:
                _given_back(hold)

            if hold.slot.holders == 0:
                self.free += 1

            self._woken()

    def send(self, hold: Hold) -> Hold:
        """Put a call out on `hold`'s turn once it is back, or on a free slot first, giving the hold it went out on."""
        return self._waited(lambda: self._sent_on(hold))

    async def asend(self, hold: Hold) -> Hold:
        """Put a call out as `send` does, without blocking the loop; a waiter cancelled takes none."""
        return await self._awaited(lambda: self._sent_on(hold))

    def sent(self, hold: Hold, out: Hold) -> None:
        """End the send `hold`'s call made on `out`: its own turn back, or a slot taken for the send alone let go."""
        if out is not hold:
            self.leave(out)

            return

        with self._lock:
            hold.lent = False
            self._woken()

    def _framed(self, maker: Hold | None) -> Hold | None:
        # Under the lock: the open maker's turn while not lent, the check and the taking one step, else a free slot.
        if maker is not None and maker.open and not maker.lent:
            maker.lent = True
            maker.slot.holders += 1

            return Hold(maker.slot, lender=maker)

        return self._fresh(lent=False)

    def _sent_on(self, hold: Hold) -> Hold | None:
        # Under the lock: the frame's own turn while it holds it (a cancelled waiter's frame may have closed), else a
        # free slot for this send alone.
        if hold.open and not hold.lent:
            hold.lent = True

            return hold

        return self._fresh(lent=True)

    def _fresh(self, *, lent: bool) -> Hold | None:
        if self.free == 0:
            return None

        self.free -= 1

        return Hold(Slot(), lent=lent)

    def _waited(self, claim: Claim) -> Hold:
        with self._lock:
            won = claim()

        if won is not None:
            return won

        ends = time.monotonic() + self.deadline

        while True:
            # Made before the lock is taken: a frame the collector closes as an object is made inside it would release
            # a slot before this waiter sleeps, and so never wake it.
            asleep = threading.Lock()

            asleep.acquire()

            with self._lock:
                won = claim()

                if won is not None:
                    return won

                self._sleeping.append(asleep)

            if not asleep.acquire(timeout=max(0.0, ends - time.monotonic())):
                return self._last(claim, asleep)

    def _last(self, claim: Claim, asleep: threading.Lock) -> Hold:
        # The deadline passed: one last look, then NoPermit.
        with self._lock:
            with contextlib.suppress(ValueError):
                self._sleeping.remove(asleep)

            won = claim()

        if won is None:
            raise NoPermit(self._refusal())

        return won

    async def _awaited(self, claim: Claim) -> Hold:
        with self._lock:
            won = claim()

        if won is not None:
            return won

        loop = asyncio.get_running_loop()

        # One deadline from the first wait, however often a release wakes it to check again. Only the waiter claims,
        # on its own loop, so one cancelled while it waits has won nothing.
        try:
            async with asyncio.timeout(self.deadline):
                while True:
                    # Made before the lock is taken, as a sync waiter's lock is.
                    woken = loop.create_future()

                    with self._lock:
                        won = claim()

                        if won is not None:
                            return won

                        self._parked[woken] = loop

                    try:
                        await woken
                    except BaseException:
                        self._unparked(woken)
                        raise
        except TimeoutError:
            raise NoPermit(self._refusal()) from None

    def _unparked(self, woken: asyncio.Future[None]) -> None:
        with self._lock:
            self._parked.pop(woken, None)

    def _woken(self) -> None:
        # Under the lock: every waiter checks again, an async one on its own loop; one whose loop has closed with it
        # waiting is woken no more. The fresh sets are made before the swap, so a release the collector makes as they
        # are wakes these waiters itself, and one it makes later wakes only its own.
        fresh: tuple[list[threading.Lock], dict[asyncio.Future[None], asyncio.AbstractEventLoop]] = ([], {})

        sleeping, self._sleeping = self._sleeping, fresh[0]
        parked, self._parked = self._parked, fresh[1]

        for asleep in sleeping:
            asleep.release()

        for woken, loop in parked.items():
            with contextlib.suppress(RuntimeError):
                loop.call_soon_threadsafe(_resolved, woken)

    def _refusal(self) -> str:
        return (
            f"no permit for a model call came free within the host's deadline of {self.deadline:g} s: every permit "
            "was busy that long"
        )


def _given_back(hold: Hold) -> None:
    # Under the lock: a closed hold's turn, none of it lent, back to its lender, and on up past each lender that has
    # closed in turn.
    lender = hold.lender

    while lender is not None:
        lender.lent = False

        if lender.open:
            return

        lender = lender.lender


def _resolved(woken: asyncio.Future[None]) -> None:
    # On the waiter's loop, where only it resolves its future.
    if not woken.done():
        woken.set_result(None)
