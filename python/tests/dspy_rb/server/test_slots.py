"""The host's slots: a frame's turn, lent one call at a time and given back once that call ends, or a free slot."""

import asyncio
import contextvars
import gc
import threading
import time
from collections.abc import Callable, Coroutine, Generator
from concurrent.futures import Future, ThreadPoolExecutor
from typing import Final

import pytest

from dspy_rb.server.slots import Hold, NoPermit, Slots
from tests.support.bounds import WAIT

# Short enough to wait out, long enough to tell one wait from two.
DEADLINE: Final = 0.5

# Long enough for a waiter to have acted on what changed.
SETTLE: Final = 0.2

# The host's slots where a call can find its frame's turn lent and a free one.
BOTH: Final = 2

# Async calls waiting at once, more than any pool of waiter threads would hold.
MANY: Final = 300

# How long each of them holds its slot.
PACE: Final = 0.002

# The points in a wait the collector is set to fire at in turn, past every allocation a wait makes.
POINTS: Final = 16

# The deadline of each of those waits: one the collector never reaches waits it out.
BRIEF: Final = 0.2


def waiting[T](call: Callable[[], T]) -> Future[T]:
    """Start `call` on a thread of its own, giving its future."""
    executor = ThreadPoolExecutor(1)
    future = executor.submit(call)

    executor.shutdown(wait=False)

    return future


def sending(slots: Slots, hold: Hold, way: str) -> Callable[[], Hold]:
    """Send on `hold` as a sync caller does, or as an async one on a loop of its own."""
    if way == "sync":
        return lambda: slots.send(hold)

    return lambda: asyncio.run(slots.asend(hold))


def taking(slots: Slots, maker: Hold | None, way: str) -> Callable[[], Hold]:
    """Take a slot for a frame made in `maker`, as a sync caller does, or as an async one on a loop of its own."""
    if way == "sync":
        return lambda: slots.take(maker)

    return lambda: asyncio.run(slots.atake(maker))


def lent(slots: Slots) -> tuple[Hold, Hold]:
    """Take a frame's hold, and lend its turn to a call made in its hooks."""
    own = slots.take(None)
    hooked = slots.take(own)

    assert hooked.lender is own

    return own, hooked


@pytest.mark.parametrize("way", ["sync", "async"])
@pytest.mark.parametrize("first", ["its turn", "a free slot"])
def test_a_send_whose_turn_is_lent_waits_for_it_or_a_free_slot_whichever_comes_first(way: str, first: str) -> None:
    """The two ways out of a send's wait: its turn back once the call made in its hooks ends, or a free slot."""
    slots = Slots(BOTH, WAIT)
    own, hooked = lent(slots)
    other = slots.take(None)
    sent = waiting(sending(slots, own, way))

    time.sleep(SETTLE)

    assert not sent.done()

    slots.leave(hooked if first == "its turn" else other)

    won = sent.result(WAIT)

    assert (won is own, won.lent, slots.free) == (first == "its turn", True, 0)

    slots.sent(own, won)

    for hold in (own, *([other] if first == "its turn" else [])):
        slots.leave(hold)

    if first != "its turn":
        slots.leave(hooked)

    assert slots.free == BOTH


@pytest.mark.parametrize("way", ["sync", "async"])
@pytest.mark.parametrize("first", ["its turn", "a free slot"])
def test_a_call_made_in_hooks_whose_turn_is_lent_waits_for_it_or_a_free_slot(way: str, first: str) -> None:
    """A second call made in a frame's hooks takes the frame's turn once the first ends, or a free slot of its own."""
    slots = Slots(BOTH, WAIT)
    own, hooked = lent(slots)
    other = slots.take(None)
    taken = waiting(taking(slots, own, way))

    time.sleep(SETTLE)

    assert not taken.done()

    slots.leave(hooked if first == "its turn" else other)

    won = taken.result(WAIT)

    assert (won.lender is own, won.slot is own.slot, own.lent) == (
        (True, True, True) if first == "its turn" else (False, False, True)
    )

    for hold in (won, own, *([other] if first == "its turn" else [hooked])):
        slots.leave(hold)

    assert slots.free == BOTH


def test_calls_made_in_hooks_on_a_host_with_free_slots_never_wait() -> None:
    """A frame's turn to the first, a free slot each to the rest, at once: as many as the host has run together."""
    slots = Slots(BOTH + 1, WAIT)
    own = slots.take(None)
    started = time.monotonic()
    fan = [slots.take(own) for _ in range(BOTH + 1)]
    took = time.monotonic() - started

    assert ([each.lender is own for each in fan], slots.free, took < SETTLE) == ([True, False, False], 0, True)


def test_a_send_takes_its_own_turn_when_both_ways_are_open() -> None:
    """A free slot of the host's is taken only while the frame's own turn is lent."""
    slots = Slots(BOTH, WAIT)
    own = slots.take(None)

    assert (slots.send(own) is own, slots.free) == (True, 1)


@pytest.mark.parametrize("way", ["sync", "async"])
@pytest.mark.parametrize("waiting_for", ["a frame's slot", "a send"])
def test_a_wait_neither_way_out_ends_fails_no_permit_at_the_deadline_and_takes_nothing(
    way: str,
    waiting_for: str,
) -> None:
    """No free slot and the frame's turn lent to the deadline: NoPermit then, and every slot back once all end."""
    slots = Slots(1, DEADLINE)
    own, hooked = lent(slots)
    started = time.monotonic()

    with pytest.raises(NoPermit):
        (taking(slots, own, way) if waiting_for == "a frame's slot" else sending(slots, own, way))()

    waited = time.monotonic() - started

    for hold in (hooked, own):
        slots.leave(hold)

    assert (DEADLINE <= waited < DEADLINE * 2, slots.free) == (True, 1)


def test_a_sync_waiter_is_woken_by_a_release_not_by_its_deadline() -> None:
    """With a long deadline, a waiting take gets the slot a moment after it comes back."""
    slots = Slots(1, WAIT)
    own = slots.take(None)
    taken = waiting(taking(slots, None, "sync"))

    time.sleep(SETTLE)
    released = time.monotonic()

    slots.leave(own)
    won = taken.result(WAIT)
    waited = time.monotonic() - released

    slots.leave(won)

    assert (waited < SETTLE, slots.free) == (True, 1)


def test_an_async_wait_woken_again_and_again_ends_at_one_deadline_from_its_first_wait() -> None:
    """Releases it cannot use wake the waiter to check again, and still its deadline counts from its first wait."""
    slots = Slots(BOTH, DEADLINE)
    own, hooked = lent(slots)
    other = slots.take(None)

    async def woken_often() -> float:
        send = asyncio.ensure_future(slots.asend(own))
        started = time.monotonic()

        # Another frame's sends, again and again: a release each time, though neither way out opens.
        while not send.done() and time.monotonic() - started < DEADLINE * 3:
            await asyncio.sleep(DEADLINE / 10)
            slots.sent(other, slots.send(other))

        await asyncio.gather(send, return_exceptions=True)

        assert isinstance(send.exception(), NoPermit)

        return time.monotonic() - started

    waited = asyncio.run(woken_often())

    for hold in (hooked, own, other):
        slots.leave(hold)

    assert (waited < DEADLINE * 1.5, slots.free) == (True, BOTH)


def test_three_hundred_async_calls_waiting_on_two_slots_all_answer_on_no_thread_of_their_own() -> None:
    """More calls waiting than a pool of waiter threads would hold: each waits on its loop, never over the slots."""
    slots = Slots(BOTH, WAIT)

    # Threads others left may end meanwhile, so it looks for any begun, not at how many there are.
    before = set(threading.enumerate())
    begun: set[threading.Thread] = set()
    now = most = 0

    async def called() -> None:
        nonlocal now, most

        hold = await slots.atake(None)
        out = await slots.asend(hold)
        now += 1
        most = max(most, now)

        await asyncio.sleep(PACE)
        now -= 1

        slots.sent(hold, out)
        slots.leave(hold)

    async def all_of_them() -> None:
        calls = asyncio.gather(*(called() for _ in range(MANY)))

        while not calls.done():
            begun.update(set(threading.enumerate()) - before)

            await asyncio.sleep(SETTLE / 20)

        await calls

    asyncio.run(all_of_them())

    assert (most, begun, slots.free) == (BOTH, set(), BOTH)


def cancelled(body: Coroutine[object, object, object]) -> None:
    """Start `body` as a task, then cancel it while it waits."""

    async def cancelling() -> None:
        task = asyncio.ensure_future(body)

        await asyncio.sleep(SETTLE)
        task.cancel()
        await asyncio.gather(task, return_exceptions=True)

    asyncio.run(cancelling())


@pytest.mark.parametrize("waiting_for", ["a frame's slot", "a send"])
def test_an_async_waiter_cancelled_as_it_waits_takes_nothing_and_gives_back_nothing_twice(
    waiting_for: str,
) -> None:
    """A cancelled waiter leaves its place, so nothing is taken for it later: once all let go, one slot is free."""
    slots = Slots(1, WAIT)
    own, hooked = lent(slots)

    cancelled(slots.atake(own) if waiting_for == "a frame's slot" else slots.asend(own))

    # The cancelled caller's frame closes, then the call made in its hooks.
    slots.leave(own)
    slots.leave(hooked)
    time.sleep(SETTLE)

    assert slots.free == 1


def test_an_async_waiter_woken_and_cancelled_in_one_step_takes_nothing() -> None:
    """A release wakes the waiter and the same step cancels it: it never runs to claim, so the slot stays free."""
    slots = Slots(1, WAIT)
    own = slots.take(None)

    async def woken_and_cancelled() -> None:
        waiter = asyncio.ensure_future(slots.atake(None))

        await asyncio.sleep(SETTLE)
        slots.leave(own)
        waiter.cancel()
        await asyncio.gather(waiter, return_exceptions=True)

    asyncio.run(woken_and_cancelled())

    assert slots.free == 1


def test_a_frame_let_go_lends_its_turn_no_more() -> None:
    """A call made in a frame closed, though it still holds the frame's context, takes a slot of its own."""
    slots = Slots(1, WAIT)
    own = slots.take(None)

    slots.leave(own)
    late = slots.take(own)

    assert (late.lender, late.slot is own.slot, slots.free) == (None, False, 0)


def test_a_frame_gives_its_turn_back_once_it_has_closed_with_nothing_it_lent_still_out() -> None:
    """A chain: the middle frame closes first, and the turn comes back to the first only once the last has ended."""
    slots = Slots(1, WAIT)
    own, hooked = lent(slots)
    last = slots.take(hooked)
    seen = [own.lent]

    slots.leave(hooked)
    seen.append(own.lent)
    slots.leave(last)
    seen.append(own.lent)
    slots.leave(own)

    assert (seen, slots.free) == ([True, True, False], 1)


def test_a_slot_goes_back_once_no_frame_holds_it() -> None:
    """A frame's close is one holder fewer, its turn given back: the slot is the host's once the last lets go."""
    slots = Slots(1, WAIT)
    own, hooked = lent(slots)
    seen = [slots.free]

    slots.leave(own)
    seen.append(slots.free)
    slots.leave(hooked)
    seen.append(slots.free)

    assert seen == [0, 0, 1]


def test_a_send_queued_behind_other_waits_still_sees_its_turn_come_back() -> None:
    """Waits on their loop, none queued for a thread: a send's turn back is seen while another waits for a free slot."""
    slots = Slots(1, DEADLINE * 4)
    own, hooked = lent(slots)

    async def both() -> float:
        frame = asyncio.ensure_future(slots.atake(None))

        await asyncio.sleep(SETTLE)
        send = asyncio.ensure_future(slots.asend(own))

        await asyncio.sleep(SETTLE)
        slots.leave(hooked)
        started = time.monotonic()
        won = await send
        waited = time.monotonic() - started

        slots.sent(own, won)
        slots.leave(own)
        slots.leave(await frame)

        return waited

    assert asyncio.run(both()) < DEADLINE
    assert slots.free == 1


class Interrupted(asyncio.SelectorEventLoop):
    """A loop whose next wake from a release meets a release made inside it, as a frame the collector closes there."""

    inside: Callable[[], None] | None = None

    def call_soon_threadsafe[*Ts](
        self,
        callback: Callable[[*Ts], object],
        *args: *Ts,
        context: contextvars.Context | None = None,
    ) -> asyncio.Handle:
        """Make the release it was given, once, then schedule the wake."""
        inside, self.inside = self.inside, None

        if inside is not None:
            inside()

        return super().call_soon_threadsafe(callback, *args, context=context)


def test_a_release_made_while_another_wakes_the_waiters_leaves_each_release_whole() -> None:
    """A frame closed inside a release's wakes, as the collector may close one: both releases end, the waiter wins."""
    slots = Slots(BOTH, WAIT)
    first, second = slots.take(None), slots.take(None)
    loop = Interrupted()
    running = threading.Thread(target=loop.run_forever, daemon=True)

    running.start()

    try:
        waiter = asyncio.run_coroutine_threadsafe(slots.atake(None), loop)

        time.sleep(SETTLE)
        loop.inside = lambda: slots.leave(second)
        slots.leave(first)
        won = waiter.result(WAIT)
    finally:
        loop.call_soon_threadsafe(loop.stop)
        running.join(WAIT)
        loop.close()

    slots.leave(won)

    assert slots.free == BOTH


class Never:
    """An awaitable that suspends once and is never resumed."""

    def __await__(self) -> Generator[None]:
        """Suspend."""
        yield


async def holding(slots: Slots, hold: Hold, box: list[object], closed: list[float]) -> None:
    """Hold `hold` until closed, as a frame's coroutine abandoned mid-call does, then let it go."""
    try:
        await Never()
    finally:
        # Its box held to the end, which keeps the cycle that only the collector breaks.
        box.clear()
        closed.append(time.monotonic())
        slots.leave(hold)


def abandoned(slots: Slots, hold: Hold, closed: list[float]) -> None:
    """Leave a coroutine holding `hold` in a cycle of its own, so only the collector closes it."""
    box: list[object] = []
    coroutine = holding(slots, hold, box, closed)

    box.append(coroutine)
    coroutine.send(None)


def armed(point: int) -> None:
    """Set the collector to fire `point` tracked allocations from now."""
    gc.set_threshold(gc.get_count()[0] + point)


def waited_out(slots: Slots, way: str, point: int) -> tuple[str, float]:
    """Wait for a free slot, the collector armed as the wait begins: won or NoPermit, and when the wait began."""
    began = time.monotonic()

    async def awaited() -> None:
        nonlocal began

        armed(point)
        began = time.monotonic()

        await slots.atake(None)

    try:
        if way == "sync":
            armed(point)
            slots.take(None)
        else:
            asyncio.run(awaited())
    except NoPermit:
        return "NoPermit", began

    return "won", began


@pytest.mark.parametrize("way", ["sync", "async"])
def test_a_frame_the_collector_closes_inside_a_wait_wakes_that_wait(way: str) -> None:
    """The collector set to fire at each point of a wait in turn: a frame it closes there gives the waiter its slot."""
    thresholds = gc.get_threshold()
    missed: list[tuple[int, str]] = []
    fired = 0

    for point in range(1, POINTS):
        slots = Slots(1, BRIEF)
        closed: list[float] = []

        gc.collect()
        abandoned(slots, slots.take(None), closed)

        try:
            outcome, began = waited_out(slots, way, point)
            ended = time.monotonic()
        finally:
            gc.set_threshold(*thresholds)

        # Closed with the wait's deadline still well ahead: the waiter must have had the slot at once. One the collector
        # closes only as the deadline's own timeout allocates is no miss.
        if closed and closed[0] < began + BRIEF / 2:
            fired += 1

            if outcome != "won" or ended - closed[0] > BRIEF / 2:
                missed.append((point, outcome))

        gc.collect()

    assert (fired > 0, missed) == (True, [])
