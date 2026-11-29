"""The host's slots: a frame's hold, joined only while open, and each send out on its frame's slot or on a free one."""

import asyncio
import time
from collections.abc import Callable, Coroutine
from concurrent.futures import Future, ThreadPoolExecutor
from typing import Final

import pytest

from dspy_rb.server.slots import Hold, NoPermit, Slot, Slots
from tests.support.bounds import WAIT

# Short enough to wait out, long enough to tell one wait from two.
DEADLINE: Final = 0.5

# Long enough for a waiter's thread to have acted on what changed.
SETTLE: Final = 0.2

# The host's slots where a send can find its own out and a free one.
BOTH: Final = 2


def waiting[T](call: Callable[[], T]) -> Future[T]:
    """Start `call` on a thread of its own, giving its future."""
    executor = ThreadPoolExecutor(1)
    future = executor.submit(call)

    executor.shutdown(wait=False)

    return future


def sending(slots: Slots, hold: Hold, way: str) -> Callable[[], Slot]:
    """Send on `hold` as a sync caller does, or as an async one on a loop of its own."""
    if way == "sync":
        return lambda: slots.send(hold)

    return lambda: asyncio.run(slots.asend(hold))


def lent(slots: Slots) -> tuple[Hold, Hold, Slot]:
    """Take a frame's hold, join it for a call made in its hooks, and put that call out on their slot."""
    own = slots.take()
    joined = slots.join(own)

    assert joined is not None

    return own, joined, slots.send(joined)


@pytest.mark.parametrize("way", ["sync", "async"])
@pytest.mark.parametrize("first", ["its own slot", "a free slot"])
def test_a_send_whose_slot_is_out_waits_for_it_or_a_free_slot_whichever_comes_first(way: str, first: str) -> None:
    """The two ways out of a send's wait: its frame's slot back from the call out on it, or one of the host's free."""
    slots = Slots.of(BOTH, WAIT)
    own, joined, out = lent(slots)
    other = slots.take()
    sent = waiting(sending(slots, own, way))

    time.sleep(SETTLE)

    assert not sent.done()

    if first == "its own slot":
        slots.sent(out)

        won = sent.result(WAIT)

        assert (won is own.slot, won.sending) == (True, True)
    else:
        slots.leave(other)

        won = sent.result(WAIT)

        assert (won is own.slot, won.holders, slots.free) == (False, 0, 0)
        slots.sent(out)

    for hold in (own, joined):
        slots.leave(hold)

    slots.sent(won)

    if first == "its own slot":
        slots.leave(other)

    assert slots.free == BOTH


def test_a_send_takes_its_own_slot_when_both_ways_are_open() -> None:
    """A free slot of the host's is taken only while the frame's own is out."""
    slots = Slots.of(BOTH, WAIT)
    own = slots.take()

    assert (slots.send(own) is own.slot, slots.free) == (True, 1)


@pytest.mark.parametrize("way", ["sync", "async"])
@pytest.mark.parametrize("waiting_for", ["a frame's slot", "a send"])
def test_a_wait_neither_way_out_ends_fails_no_permit_at_the_deadline_and_takes_nothing(
    way: str,
    waiting_for: str,
) -> None:
    """No free slot and the frame's own out to the deadline: NoPermit then, and every slot back once all end."""
    slots = Slots.of(1, DEADLINE)
    own, joined, out = lent(slots)
    taking: Callable[[], object] = slots.take if way == "sync" else lambda: asyncio.run(slots.atake())
    started = time.monotonic()

    with pytest.raises(NoPermit):
        (taking if waiting_for == "a frame's slot" else sending(slots, own, way))()

    waited = time.monotonic() - started

    slots.sent(out)

    for hold in (joined, own):
        slots.leave(hold)

    assert (DEADLINE <= waited < DEADLINE * 2, slots.free) == (True, 1)


def test_an_async_wait_queued_for_a_thread_counts_its_deadline_from_its_first_wait() -> None:
    """Two waits on one waiter thread, no slot free: the queued one fails at its deadline, not a deadline later."""
    slots = Slots(0, DEADLINE, ThreadPoolExecutor(1))

    async def both() -> tuple[Hold | BaseException, Hold | BaseException]:
        return await asyncio.gather(slots.atake(), slots.atake(), return_exceptions=True)

    started = time.monotonic()
    outcomes = asyncio.run(both())
    waited = time.monotonic() - started

    assert ([type(each) for each in outcomes], waited < DEADLINE * 1.5) == ([NoPermit, NoPermit], True)


def cancelled(body: Coroutine[object, object, object]) -> None:
    """Start `body` as a task, then cancel it while it waits."""

    async def cancelling() -> None:
        task = asyncio.ensure_future(body)

        await asyncio.sleep(SETTLE)
        task.cancel()
        await asyncio.gather(task, return_exceptions=True)

    asyncio.run(cancelling())


@pytest.mark.parametrize("waiting_for", ["a frame's slot", "a send"])
def test_a_slot_an_async_waiter_wins_after_its_caller_is_cancelled_goes_straight_back(waiting_for: str) -> None:
    """A cancelled waiter's thread waits on, and what it wins goes back: once every frame lets go, the slot is free."""
    slots = Slots.of(1, WAIT)
    own, joined, out = lent(slots)

    if waiting_for == "a frame's slot":
        cancelled(slots.atake())
    else:
        cancelled(slots.asend(own))

    # The cancelled caller's frame closes, then the call out on its slot ends and its own frame closes.
    slots.leave(own)
    slots.sent(out)
    slots.leave(joined)
    time.sleep(SETTLE)

    assert slots.free == 1


def test_a_frame_let_go_shares_its_slot_no_more() -> None:
    """A frame closed is joined no more, though a call it left still holds its context: its slot has gone back."""
    slots = Slots.of(1, WAIT)
    own = slots.take()

    slots.leave(own)

    assert (slots.join(own), slots.free) == (None, 1)


def test_a_slot_goes_back_once_no_frame_holds_it_and_no_call_is_out_on_it() -> None:
    """A frame's close is one holder fewer, and nothing else: a call out on the slot keeps it from the host."""
    slots = Slots.of(1, WAIT)
    own, joined, out = lent(slots)
    seen = [slots.free]

    slots.leave(own)
    seen.append(slots.free)
    slots.sent(out)
    seen.append(slots.free)
    slots.leave(joined)
    seen.append(slots.free)

    assert (seen, own.slot.sending) == ([0, 0, 0, 1], False)


def test_a_send_queued_behind_other_waits_still_sees_its_own_slot_come_back() -> None:
    """Async waits on threads enough: a send's own slot back is seen while another waits for a free slot."""
    slots = Slots.of(1, DEADLINE * 4)
    own, joined, out = lent(slots)

    async def both() -> float:
        frame = asyncio.ensure_future(slots.atake())

        await asyncio.sleep(SETTLE)
        send = asyncio.ensure_future(slots.asend(own))

        await asyncio.sleep(SETTLE)
        slots.sent(out)
        started = time.monotonic()
        won = await send
        waited = time.monotonic() - started

        slots.sent(won)

        for hold in (joined, own):
            slots.leave(hold)

        slots.leave(await frame)

        return waited

    assert asyncio.run(both()) < DEADLINE
    assert slots.free == 1
