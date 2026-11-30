"""The frame and the mark: each model call counted once it goes out, ended for certain, its slot held and lent."""

import asyncio
import contextlib
import contextvars
import gc
import json
import subprocess
import sys
import threading
import time
from collections.abc import Coroutine, Iterator
from dataclasses import dataclass, field
from pathlib import Path
from typing import Final, cast

import dspy
import pytest
from dspy.clients import execution
from dspy.lm15 import RateLimitError, Request, Response
from dspy.utils.callback import BaseCallback

from dspy_rb.server import calls, facts, pulse
from dspy_rb.server.serve import Server
from dspy_rb.server.slots import NoPermit, Slots
from dspy_rb.server.traffic import Exchange, Halted
from dspy_rb.values import Hosting
from dspy_rb.wire.shapes import Completed, Evaluated, Generated, JsonValue, Stopped
from tests.support.bounds import WAIT, wait_until
from tests.support.engine import AsyncEngine, AsyncPaced, Engine, Gauge, Ledger, Meter, Paced, lm
from tests.support.guarding_host import Guarding, Screening
from tests.support.peer import Peer, Start, shut
from tests.support.programs import predictor
from tests.support.recording import recorder, replied, serving

ROOT = Path(__file__).resolve().parents[3]

# A host's deadline short enough that a slot lost fails a call at once.
DEADLINE: Final = 0.5

# Long enough for several of the pulse's short intervals, and for a waiter's deadline to pass.
QUIET: Final = 0.3

# Async calls gathered at once on a host of two slots.
MANY: Final = 300

# The calls a program makes through to_thread, asyncify and streamify.
WRAPPED: Final = 3


class Stop(BaseException):
    """A host's stop, a BaseException as a host's own is."""


class Stopping(BaseCallback):
    """A callback that stops every call as it starts."""

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Stop the call."""
        del call_id, instance, inputs
        reason = "the cap is reached"

        raise Stop(reason)


class StoppingAtEnd(BaseCallback):
    """A callback that stops every call as it ends."""

    def on_lm_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None:
        """Stop, the call made."""
        del call_id, outputs, exception
        reason = "the cap is reached"

        raise Stop(reason)


@dataclass
class Adding(BaseCallback):
    """A host's callback that, as the first call starts, adds one that stops every later call."""

    added: list[BaseCallback] = field(default_factory=list[BaseCallback])

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Add the stopping callback once."""
        del call_id, instance, inputs

        if not self.added:
            self.added.append(Stopping())
            dspy.settings.callbacks.append(self.added[0])


@dataclass
class GuardingAtEnd(BaseCallback):
    """An LM's own callback that has the guard check each call as it ends."""

    guard: dspy.BaseLM

    def on_lm_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None:
        """Make the guard call."""
        del call_id, outputs, exception

        self.guard("Was that allowed?")


@dataclass
class Asking(BaseCallback):
    """An LM's own callback that runs a module making a model call on the guard as each call starts."""

    guard: dspy.BaseLM

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Run the module."""
        del call_id, instance, inputs

        dspy.Predict("text -> allowed: bool")(text="Is this prompt allowed?", lm=self.guard)


@dataclass
class Fanning(BaseCallback):
    """An LM's own callback that makes three guard calls at once as each call starts."""

    guard: dspy.BaseLM

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Make the three guard calls on a loop of its own."""
        del call_id, instance, inputs

        asyncio.run(self._checked())

    async def _checked(self) -> None:
        await asyncio.gather(*(self.guard.acall(f"Is part {each} allowed?") for each in range(3)))


def named(name: str, engine: Engine, *callbacks: BaseCallback, **options: object) -> dspy.LM:
    """Make an LM named `name` on `engine`, sync and async, uncached and without retries, with its own callbacks."""
    async_engine = AsyncPaced(engine) if isinstance(engine, Paced) else AsyncEngine(engine)

    return dspy.LM(
        name,
        engine=engine,
        async_engine=async_engine,
        cache=False,
        num_retries=0,
        callbacks=list(callbacks),
        **options,
    )


def hosted(deadline: float = DEADLINE, **lms: dspy.BaseLM) -> Hosting:
    """Host `lms` with Stop as the host's stop."""
    return Hosting(lms=lms, stops=(Stop,), deadline=deadline)


def asked(request_id: int, host: str, **changes: JsonValue) -> dict[str, JsonValue]:
    """Make a call request of a predictor on the host's LM `host`, with the chat adapter."""
    return {
        "id": request_id,
        "kind": "call",
        "predictor": predictor(),
        "lm": {"host": host},
        "adapter": {"kind": "chat", "options": {}},
        "inputs": {"question": "Capital of France?"},
        **changes,
    }


def evaluated(request_id: int, host: str, rows: int, workers: int) -> dict[str, JsonValue]:
    """Make an evaluate of `rows` rows on `workers` threads, on the host's LM `host`."""
    devset: list[JsonValue] = [
        {"record": {"question": f"Q{each}?", "answer": "Paris"}, "input_keys": ["question"]} for each in range(rows)
    ]

    return {
        "id": request_id,
        "kind": "evaluate",
        "program": predictor(),
        "devset": devset,
        "metric": {"name": "answer_exact_match"},
        "lm": {"host": host},
        "adapter": {"kind": "chat", "options": {}},
        "options": {"num_threads": workers},
        "overrides": {},
    }


def free(slots: Slots | None, count: int) -> bool:
    """Whether all `count` of the host's slots are free."""
    assert slots is not None

    return slots.free == count


def models(peer: Peer, request_id: int) -> list[str]:
    """Name the models of the calls Python wrote for `request_id`, in the order written."""
    return [made.model for made in peer.calls(request_id)]


@pytest.fixture
def loop() -> Iterator[asyncio.AbstractEventLoop]:
    """Give a long-lived event loop on a thread of its own, as a host's, stopped and closed after the test."""
    running = asyncio.new_event_loop()
    thread = threading.Thread(target=running.run_forever, daemon=True)

    thread.start()
    yield running
    running.call_soon_threadsafe(running.stop)
    thread.join(WAIT)
    running.close()


def on(loop: asyncio.AbstractEventLoop, body: Coroutine[object, object, object]) -> None:
    """Run `body` on `loop` in this thread's context, as a host hands its loop work, waiting within a bound."""
    asyncio.run_coroutine_threadsafe(body, loop).result(WAIT)


@pytest.mark.usefixtures("host_config")
@pytest.mark.parametrize("where", ["own", "settings", "added", "direct"])
def test_a_stop_in_a_start_hook_sends_nothing_counts_nothing_and_keeps_no_slot(
    peer: Peer,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
    where: str,
) -> None:
    """A stop an LM's own, a settings or an added hook raises: never sent, never counted, slot back, then silence."""
    monkeypatch.setattr(pulse, "ALIVE_INTERVAL", QUIET / 6)
    engine = Engine(answers={"answer": "Paris"}, raw="Paris." if where == "direct" else None)
    model = lm(engine, callbacks=[Stopping()] if where in {"own", "direct"} else [])

    dspy.configure(callbacks={"settings": [Stopping()], "added": [Adding()]}.get(where, []))
    server = Server(peer.channel, threads=1, hosting=hosted(standin=model))
    requests: dict[str, dict[str, JsonValue]] = {
        "own": asked(1, "standin"),
        "settings": asked(1, "standin"),
        "added": evaluated(1, "standin", rows=2, workers=1),
        "direct": {"id": 1, "kind": "generate", "lm": {"host": "standin"}, "prompt": "Hi", "options": {}},
    }

    running(server)

    reply = peer.ask(requests[where])
    sent = 1 if where == "added" else 0

    time.sleep(QUIET)
    quiet = peer.alive

    assert isinstance(reply, Stopped)
    assert (reply.unrecorded, reply.running, len(engine.requests), len(peer.calls(1))) == (0, 0, sent, sent)
    assert free(server.slots, 1)

    time.sleep(QUIET)

    assert peer.alive == quiet


@pytest.mark.parametrize("hook", ["guard at start", "guard at end", "module", "module with a call", "guard in a guard"])
def test_a_guard_call_or_a_module_in_an_lms_hook_on_a_one_slot_host_is_recorded_beside_its_call(
    peer: Peer,
    running: Start,
    hook: str,
) -> None:
    """A call made in a call's own hooks takes its turn on its slot, so a host of one slot answers, recording all."""
    guard = named("standin/guard", Engine(answers={"allowed": "True"}))
    guarded = named("standin/guarded", Engine(answers={"allowed": "True"}), Guarding(guard))
    callback = {
        "guard at start": Guarding(guard),
        "guard at end": GuardingAtEnd(guard),
        "module": Screening(),
        "module with a call": Asking(guard),
        "guard in a guard": Guarding(guarded),
    }[hook]
    task = lm(Engine(answers={"answer": "Paris"}), callbacks=[callback])
    server = Server(peer.channel, threads=1, hosting=hosted(task=task))
    made = {
        "guard at end": ["standin/model", "standin/guard"],
        "module": ["standin/model"],
        "guard in a guard": ["standin/guard", "standin/guarded", "standin/model"],
    }

    running(server)

    reply = peer.ask(asked(1, "task"))

    assert isinstance(reply, Completed)
    assert models(peer, 1) == made.get(hook, ["standin/guard", "standin/model"])
    assert (reply.unrecorded, reply.running, free(server.slots, 1)) == (0, 0, True)


def test_guard_calls_on_more_workers_than_slots_all_answer_and_a_ledger_admits_no_more_than_the_slots(
    peer: Peer,
    running: Start,
) -> None:
    """2 slots, 4 workers, a guard call in each call's start: all answer, later calls too, and the ledger stays at 2."""
    ledger = Ledger()
    guard = named("standin/guard", Paced(raw="allowed"))
    guarded = lm(Paced(answers={"answer": "Paris"}), callbacks=[ledger, Guarding(guard)])
    screened = lm(Engine(answers={"answer": "Paris"}), callbacks=[Screening()])
    server = Server(peer.channel, threads=2, hosting=hosted(deadline=WAIT, guarded=guarded, screened=screened))

    running(server)

    scored = peer.ask(evaluated(1, "guarded", rows=8, workers=4))
    later = [peer.ask(asked(each, "screened")) for each in range(2, 5)]

    assert isinstance(scored, Evaluated)
    assert (len(peer.calls(1)), scored.unrecorded, ledger.most) == (16, 0, 2)
    assert all(isinstance(each, Completed) for each in later)
    assert free(server.slots, 2)


@pytest.mark.parametrize("count", [1, 2, 3])
def test_calls_made_at_once_in_one_hook_take_the_calls_turn_in_turn_or_free_slots_and_a_ledger_admits_the_slots(
    peer: Peer,
    running: Start,
    count: int,
) -> None:
    """Three guard calls at once in one hook: the call's turn in turn, or free slots at once; a ledger at the slots."""
    paced, ledger = Paced(raw="allowed", pause=0.1), Ledger()
    guard = named("standin/guard", paced, ledger)
    task = lm(Engine(answers={"answer": "Paris"}), callbacks=[Fanning(guard)])
    server = Server(peer.channel, threads=count, hosting=hosted(task=task))

    running(server)

    reply = peer.ask(asked(1, "task"))

    assert isinstance(reply, Completed)
    assert (models(peer, 1), paced.gauge.most, ledger.most) == (
        ["standin/guard"] * 3 + ["standin/model"],
        count,
        count,
    )
    assert free(server.slots, count)


@dataclass
class Noting(Engine):
    """An engine that notes, as it answers, how many of the host's slots are free."""

    slots: Slots | None = None
    free: list[int] = field(default_factory=list[int])

    def complete(self, request: Request) -> Response:
        """Note the free slots, then answer."""
        assert self.slots is not None

        self.free.append(self.slots.free)

        return super().complete(request)


@dataclass
class OtherRequest(BaseCallback):
    """An LM's own callback that, as each call starts, makes a guard call of another request."""

    guard: dspy.BaseLM
    other: facts.Recorder

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Make the guard call as the other request's."""
        del call_id, instance, inputs

        with serving(self.other):
            self.guard("For the other request?")


def test_a_call_of_another_request_made_in_a_frames_hooks_never_takes_its_turn(peer: Peer) -> None:
    """Two requests of one host, the second's call made in the first's hooks: it takes the free slot, not the turn."""
    slots = Slots(2, DEADLINE)
    first = recorder(peer, 1, slots)
    noting = Noting(raw="allowed", slots=slots)
    model = named(
        "standin/model",
        Engine(raw="ok"),
        OtherRequest(named("standin/guard", noting), facts.Recorder(peer.channel, Exchange(2), slots=slots)),
    )

    with serving(first):
        model("hi")

    assert (noting.free, sorted(peer.made().model for _ in range(2)), free(slots, 2)) == (
        [0],
        ["standin/guard", "standin/model"],
        True,
    )


@dataclass
class Leaving(BaseCallback):
    """An LM's own callback that, as each call starts, leaves a guard call running on a thread, back once it is out."""

    guard: dspy.BaseLM
    gauge: Gauge
    left: list[threading.Thread] = field(default_factory=list[threading.Thread])

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Start the guard call in the call's own context, and return once the provider is answering it."""
        del call_id, instance, inputs
        answering = self.gauge.now
        thread = threading.Thread(target=contextvars.copy_context().run, args=(self.guard, "Is this allowed?"))

        thread.start()
        self.left.append(thread)
        wait_until(lambda: self.gauge.now > answering)


@pytest.mark.parametrize("layout", ["1 slot", "2 slots, the other busy", "2 slots, the other free"])
def test_a_call_sent_while_its_hooks_call_is_out_on_its_slot_waits_for_it_or_takes_a_free_one(
    peer: Peer,
    loop: asyncio.AbstractEventLoop,
    layout: str,
) -> None:
    """Its slot back from the guard call, or a free one first: the call answers, never more out than the slots."""
    count, busy = (1, 0) if layout == "1 slot" else (2, int(layout.endswith("busy")))
    gauge = Gauge()
    leaving = Leaving(named("standin/guard", Paced(raw="allowed", pause=0.2, gauge=gauge)), gauge)
    model = named("standin/model", Paced(raw="ok", gauge=gauge), leaving)

    # Out for longer than the host's deadline, so only the call's own slot can serve it in time.
    holder = named("standin/busy", Paced(raw="busy", pause=DEADLINE * 2, gauge=gauge))
    slots = Slots(count, DEADLINE)
    recorded = recorder(peer, 1, slots)

    with serving(recorded):
        holding = [
            threading.Thread(target=contextvars.copy_context().run, args=(holder, "Hold the other slot."))
            for _ in range(busy)
        ]

        for thread in holding:
            thread.start()

        wait_until(lambda: gauge.now == busy)
        on(loop, model.acall("hi"))

    for thread in [*leaving.left, *holding]:
        thread.join(WAIT)

    assert (len([peer.made() for _ in range(2 + busy)]), gauge.most, free(slots, count)) == (2 + busy, count, True)


@dataclass
class Lingering(BaseCallback):
    """An LM's own callback that leaves a guard call to start once the call it was made in has ended."""

    guard: dspy.BaseLM
    way: str
    tasks: list[asyncio.Task[object]] = field(default_factory=list[asyncio.Task[object]])
    threads: list[threading.Thread] = field(default_factory=list[threading.Thread])

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Leave a task that waits out the call first."""
        del call_id, instance, inputs

        if self.way == "a start hook's task, begun after its call":
            self.tasks.append(asyncio.get_running_loop().create_task(self._later()))

    def on_lm_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None:
        """Leave a task, or a thread in the call's context, to make the guard call."""
        del call_id, outputs, exception

        if self.way == "an end hook's task":
            self.tasks.append(asyncio.get_running_loop().create_task(self.guard.acall("Was that allowed?")))
        elif self.way == "an end hook's thread":
            thread = threading.Thread(target=contextvars.copy_context().run, args=(self._paused,))

            thread.start()
            self.threads.append(thread)

    async def _later(self) -> object:
        await asyncio.sleep(QUIET)

        return await self.guard.acall("Is this allowed?")

    def _paused(self) -> None:
        time.sleep(QUIET / 6)
        self.guard("Was that allowed?")


@pytest.mark.parametrize(
    "way",
    ["an end hook's task", "a start hook's task, begun after its call", "an end hook's thread"],
)
def test_a_call_a_hook_leaves_to_start_once_its_call_has_ended_takes_a_slot_of_its_own(
    peer: Peer,
    loop: asyncio.AbstractEventLoop,
    way: str,
) -> None:
    """A closed frame shares its slot no more: on 1 slot, the late guard call waits for the next call's to come back."""
    gauge = Gauge()
    lingering = Lingering(named("standin/guard", Paced(raw="allowed", pause=QUIET, gauge=gauge)), way)
    model = named("standin/model", Paced(raw="ok", gauge=gauge), lingering)
    other = named("standin/other", Paced(raw="other", pause=QUIET, gauge=gauge))
    slots = Slots(1, WAIT)
    recorded = recorder(peer, 1, slots)

    async def called() -> None:
        await model.acall("hi")
        await other.acall("next")
        await asyncio.gather(*lingering.tasks)

    with serving(recorded):
        if way.endswith("thread"):
            model("hi")
            other("next")
        else:
            on(loop, called())

    for thread in lingering.threads:
        thread.join(WAIT)

    assert (sorted(peer.made().model for _ in range(3)), gauge.most, free(slots, 1)) == (
        ["standin/guard", "standin/model", "standin/other"],
        1,
        True,
    )


@dataclass
class Auditing(BaseCallback):
    """The guard LM's own callback: as each of its calls ends, an audit call left running beside it."""

    audit: dspy.BaseLM
    way: str
    tasks: list[asyncio.Task[object]] = field(default_factory=list[asyncio.Task[object]])
    threads: list[threading.Thread] = field(default_factory=list[threading.Thread])

    def on_lm_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None:
        """Leave the audit call on a thread in the guard's context, or as a task of its loop."""
        del call_id, outputs, exception

        if self.way == "a task":
            self.tasks.append(asyncio.get_running_loop().create_task(self.audit.acall("Log it.")))

            return

        thread = threading.Thread(target=contextvars.copy_context().run, args=(self.audit, "Log it."))

        thread.start()
        self.threads.append(thread)

        # Long enough for the audit's frame to open while the guard's is still open.
        time.sleep(QUIET / 6)


@pytest.mark.parametrize("way", ["a thread", "a task"])
def test_a_call_whose_guard_left_an_audit_out_on_their_slot_waits_for_the_audit(
    peer: Peer,
    loop: asyncio.AbstractEventLoop,
    way: str,
) -> None:
    """The guard's close leaves the slot out while its audit is: on 1 slot, one call with the provider at once."""
    gauge = Gauge()
    auditing = Auditing(named("standin/audit", Paced(raw="logged", pause=QUIET, gauge=gauge)), way)
    guard = named("standin/guard", Paced(raw="allowed", gauge=gauge), auditing)
    model = named("standin/model", Paced(raw="ok", pause=QUIET, gauge=gauge), Guarding(guard))
    slots = Slots(1, WAIT)
    recorded = recorder(peer, 1, slots)

    async def called() -> None:
        await model.acall("hi")
        await asyncio.gather(*auditing.tasks)

    with serving(recorded):
        if way == "a thread":
            model("hi")
        else:
            on(loop, called())

    for thread in auditing.threads:
        thread.join(WAIT)

    assert (sorted(peer.made().model for _ in range(3)), gauge.most, free(slots, 1)) == (
        ["standin/audit", "standin/guard", "standin/model"],
        1,
        True,
    )


@dataclass
class Consulting(Engine):
    """An engine that asks another LM before it answers, as one that routes through another LM would."""

    other: dspy.BaseLM | None = None

    def complete(self, request: Request) -> Response:
        """Ask the other LM, then answer."""
        assert self.other is not None

        self.other("Which answer?")

        return super().complete(request)


@pytest.mark.parametrize("count", [1, 2])
def test_a_call_made_inside_a_send_needs_a_free_slot_so_one_slot_fails_it_no_permit(peer: Peer, count: int) -> None:
    """The outer call's slot stays out while it is sent: on 2 slots the inner call takes the other, on 1 it cannot."""
    engine = Consulting(raw="ok", other=named("standin/other", Engine(raw="this one")))
    model = named("standin/model", engine)
    slots = Slots(count, DEADLINE)
    recorded = recorder(peer, 1, slots)
    outcome = "answered"

    with serving(recorded):
        try:
            model("hi")
        except NoPermit:
            outcome = "NoPermit"

    made = sorted(peer.made().model for _ in range(count))

    assert (outcome, made, free(slots, count)) == (
        ("NoPermit", ["standin/model"], True) if count == 1 else ("answered", ["standin/model", "standin/other"], True)
    )


class Direct(dspy.LM):
    """An LM class whose own call goes straight to DSPy's send, never through BaseLM's call and so no frame."""

    def __call__(self, prompt: str | None = None, **options: object) -> list[str | dict[str, object] | None]:
        """Send the call as BaseLM's body does, without its callbacks, giving its outputs."""
        return [*execution.execute(self, execution.prepare(self, prompt, dict(options))).outputs]


@pytest.mark.parametrize("where", ["alone", "in another call's hooks"])
def test_a_call_that_reaches_no_frame_holds_at_the_mark_as_a_frame_opened_there_would(peer: Peer, where: str) -> None:
    """On 1 slot: alone, it takes the slot at the mark; in another's hooks, it joins that call's, as a frame does."""
    direct = Direct("standin/direct", engine=Engine(raw="allowed"), cache=False, num_retries=0)
    model = named("standin/model", Engine(raw="ok"), Guarding(direct))
    slots = Slots(1, DEADLINE)
    recorded = recorder(peer, 1, slots)

    with serving(recorded):
        (direct if where == "alone" else model)("hi")

    made = sorted(peer.made().model for _ in range(1 if where == "alone" else 2))
    expected = ["standin/direct"] if where == "alone" else ["standin/direct", "standin/model"]

    assert (made, free(slots, 1)) == (expected, True)


@pytest.mark.usefixtures("host_config")
@pytest.mark.parametrize("where", ["settings", "own"])
def test_a_stop_in_an_end_hook_reaches_the_request_and_its_call_is_recorded_once(
    peer: Peer,
    running: Start,
    where: str,
) -> None:
    """A stop a settings or an LM's own end hook raises stops the request, the call made recorded once."""
    task = lm(Engine(answers={"answer": "Paris"}), callbacks=[StoppingAtEnd()] if where == "own" else [])

    dspy.configure(callbacks=[StoppingAtEnd()] if where == "settings" else [])
    server = Server(peer.channel, threads=1, hosting=hosted(task=task))

    running(server)

    reply = peer.ask(asked(1, "task"))

    assert isinstance(reply, Stopped)
    assert ([made.outcome for made in peer.calls(1)], reply.unrecorded, reply.running) == (["completed"], 0, 0)
    assert free(server.slots, 1)


@pytest.mark.parametrize(
    "layout",
    ["gather, one failing at once", "hedge, the loser left", "hedge, the loser cancelled"],
)
def test_async_calls_a_program_leaves_running_or_cancels_are_each_recorded(
    peer: Peer,
    loop: asyncio.AbstractEventLoop,
    layout: str,
) -> None:
    """Calls run at once on one loop each end for certain: one left running is counted so, and recorded as it ends."""
    fast = Engine(error=RateLimitError("slow down", provider="standin")) if layout.startswith("gather") else Engine()
    slow = Engine()
    first = named("standin/fast", fast)
    second = dspy.LM("standin/slow", engine=slow, async_engine=AsyncEngine(slow, delay=0.5), cache=False)
    recorded = recorder(peer, 1)

    async def fan() -> None:
        tasks = [asyncio.ensure_future(first.acall("a")), asyncio.ensure_future(second.acall("b"))]

        if layout.startswith("gather"):
            with contextlib.suppress(Exception):
                await asyncio.gather(*tasks)

            return

        _, pending = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)

        if layout.endswith("cancelled"):
            for each in pending:
                each.cancel()

            await asyncio.gather(*pending, return_exceptions=True)

    with serving(recorded):
        on(loop, fan())

    counts = replied(recorded)
    ended = {each.model: each for each in (peer.made(), peer.made())}

    assert counts == ((0, 0) if layout.endswith("cancelled") else (0, 1))
    assert sorted(ended) == ["standin/fast", "standin/slow"]
    assert ended["standin/fast"].outcome == ("failed" if layout.startswith("gather") else "completed")

    if layout.endswith("cancelled"):
        error = ended["standin/slow"].error

        assert error is not None
        assert error.ancestry[0] == "CancelledError"
    else:
        assert ended["standin/slow"].outcome == "completed"


def test_an_async_call_cancelled_while_it_waits_for_a_slot_gives_the_slot_back(
    peer: Peer,
    loop: asyncio.AbstractEventLoop,
) -> None:
    """A hedge's loser cancelled as it waits for the one slot takes nothing, and the slot comes back to the host."""
    holder, waiter = Engine(), Engine()
    holding = dspy.LM("standin/holder", engine=holder, async_engine=AsyncEngine(holder, delay=0.3), cache=False)
    waiting = named("standin/waiter", waiter)
    slots = Slots(1, DEADLINE * 2)
    recorded = recorder(peer, 1, slots)

    async def hedged() -> None:
        first = asyncio.ensure_future(holding.acall("a"))

        await asyncio.sleep(0.05)
        second = asyncio.ensure_future(waiting.acall("b"))

        await asyncio.sleep(0.05)
        second.cancel()
        await asyncio.gather(first, second, return_exceptions=True)

    with serving(recorded):
        on(loop, hedged())

    wait_until(lambda: free(slots, 1), DEADLINE * 4)

    assert (len(holder.requests), waiter.requests, replied(recorded)) == (1, [], (0, 0))


def test_three_hundred_async_calls_on_two_slots_all_answer(peer: Peer, loop: asyncio.AbstractEventLoop) -> None:
    """Waiters wait on their loop, on no thread and off the loop's executor DSPy's steps need: 2 slots serve 300."""
    paced = Paced(raw="ok", pause=0.005)
    model = named("standin/model", paced)
    slots = Slots(2, DEADLINE * 6)
    recorded = recorder(peer, 1, slots)
    outcomes: list[object] = []

    async def gathered() -> None:
        outcomes.extend(
            await asyncio.gather(*(model.acall(f"q{each}") for each in range(MANY)), return_exceptions=True),
        )

    with serving(recorded):
        on(loop, gathered())

    assert (outcomes, paced.gauge.most, replied(recorded)) == ([["ok"]] * MANY, 2, (0, 0))
    assert len([peer.made() for _ in range(MANY)]) == MANY


def test_a_call_waiting_for_a_slot_as_its_request_replies_is_never_sent_and_runs_no_hook(peer: Peer) -> None:
    """The stop is checked again once its slot comes: a call let in after the reply goes nowhere; Ruby hears of all."""
    gate = threading.Event()
    holder, late = Engine(gate=gate), Engine()
    meter = Meter()
    holding, waiting = named("standin/holder", holder), named("standin/late", late, meter)
    recorded = recorder(peer, 1, Slots(1, WAIT))
    outcomes: dict[str, str] = {}

    def called(model: dspy.LM, name: str) -> None:
        with serving(recorded):
            try:
                model("hi")
                outcomes[name] = "sent"
            except BaseException as raised:  # noqa: BLE001 - the outcome is what is checked.
                outcomes[name] = type(raised).__name__

    threads = [
        threading.Thread(target=called, args=(each, name)) for each, name in ((holding, "holder"), (waiting, "late"))
    ]

    threads[0].start()
    wait_until(lambda: holder.requests)
    threads[1].start()
    time.sleep(QUIET)
    counts = replied(recorded)

    gate.set()

    for thread in threads:
        thread.join(WAIT)

    assert (counts, outcomes) == ((0, 1), {"holder": "sent", "late": "Halted"})
    assert (late.requests, meter.starts, peer.made().model) == ([], [], "standin/holder")

    with pytest.raises(TimeoutError):
        peer.line(QUIET)


@dataclass
class Cancelling(BaseCallback):
    """An LM's own callback that, as each call starts, cancels the call's request, then has the guard check the call."""

    guard: dspy.BaseLM
    recorded: facts.Recorder

    # On a thread in the request's context but outside the call's frame, as ParallelExecutor's workers are.
    apart: bool
    refused: list[float] = field(default_factory=list[float])

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Cancel the request, then make the guard call, here or on a thread of its own."""
        del call_id, instance, inputs
        self.recorded.exchange.cancelled = True

        if not self.apart:
            self._checked()

            return

        thread = threading.Thread(target=self._checked)

        thread.start()
        thread.join(WAIT)

    def _checked(self) -> None:
        started = time.monotonic()

        try:
            with serving(self.recorded):
                self.guard("Is this allowed?")
        except Halted:
            self.refused.append(time.monotonic() - started)


@pytest.mark.parametrize("where", ["in its hooks", "on a thread its hook starts"])
def test_a_call_made_in_a_hook_of_a_stopped_request_runs_no_host_hook_and_waits_for_no_slot(
    peer: Peer,
    where: str,
) -> None:
    """The stop is checked as a frame opens: the guard call is refused before its own hooks and before any slot wait."""
    meter, guarding, engine = Meter(), Engine(raw="allowed"), Engine(raw="ok")
    slots = Slots(1, DEADLINE)
    recorded = recorder(peer, 1, slots)
    cancelling = Cancelling(named("standin/guard", guarding, meter), recorded, apart=where != "in its hooks")
    model = named("standin/model", engine, cancelling)

    with serving(recorded), pytest.raises(Halted):
        model("hi")

    assert (meter.starts, guarding.requests, engine.requests, free(slots, 1)) == ([], [], [], True)
    assert (len(cancelling.refused), all(each < DEADLINE / 2 for each in cancelling.refused)) == (1, True)


def test_a_call_in_its_start_hooks_as_its_request_replies_is_never_sent(peer: Peer) -> None:
    """The mark counts a call only under the reply's lock, so one whose hooks outlast the reply is never sent."""
    hold, holding = threading.Event(), threading.Event()
    engine = Engine(raw="ok")

    class Holding(BaseCallback):
        """A host's callback that holds the call in its start, as a slow ledger would."""

        def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
            """Hold the call until the test lets it go."""
            del call_id, instance, inputs
            holding.set()
            hold.wait(WAIT)

    model = named("standin/model", engine, Holding())
    recorded = recorder(peer, 1, Slots(1, WAIT))
    raised: list[str] = []

    def called() -> None:
        with serving(recorded):
            try:
                model("hi")
            except BaseException as error:  # noqa: BLE001 - the outcome is what is checked.
                raised.append(type(error).__name__)

    thread = threading.Thread(target=called)

    thread.start()
    holding.wait(WAIT)
    counts = replied(recorded)

    hold.set()
    thread.join(WAIT)

    assert (counts, raised, engine.requests) == ((0, 0), ["Halted"], [])

    with pytest.raises(TimeoutError):
        peer.line(QUIET)


def test_calls_through_to_thread_asyncify_and_streamify_are_each_recorded_once(
    peer: Peer,
    loop: asyncio.AbstractEventLoop,
) -> None:
    """A call on asyncio.to_thread, a program through dspy.asyncify whose task is cancelled, and a streamed one."""
    engine = Paced(answers={"answer": "Paris"}, pause=0.2)
    model = named("standin/model", engine)
    recorded = recorder(peer, 1)
    asking = dspy.Predict("question -> answer")

    async def run() -> None:
        await asyncio.to_thread(model, "on a thread")
        task = asyncio.ensure_future(dspy.asyncify(asking)(question="Capital of France?"))

        # Cancelled while its call runs on DSPy's worker thread, which carries on.
        await asyncio.sleep(0.1)
        task.cancel()
        await asyncio.gather(task, return_exceptions=True)

        async for _ in dspy.streamify(asking)(question="Capital of France?"):
            pass

    with serving(recorded), dspy.context(lm=model, adapter=dspy.ChatAdapter()):
        on(loop, run())

    wait_until(lambda: len(engine.requests) == WRAPPED)

    assert [peer.made().outcome for _ in range(WRAPPED)] == ["completed"] * WRAPPED
    assert replied(recorded) == (0, 0)

    with pytest.raises(TimeoutError):
        peer.line(QUIET)


@dataclass
class Retried(Engine):
    """An engine whose first answer is a rate limit that asks for a short wait."""

    limited: bool = False

    def complete(self, request: Request) -> Response:
        """Refuse once, then answer."""
        if not self.limited:
            self.limited = True
            message = "slow down"

            raise RateLimitError(message, provider="standin", retry_after=0.01)

        return super().complete(request)


def test_a_cache_hit_candidates_and_a_retry_are_one_call_each(peer: Peer) -> None:
    """A cache hit is marked with the cost of the call it repeats; n=3 is one call of three outputs; a retry is one."""
    cached_engine, retried = Engine(raw="ok", cost=0.0025), Retried(raw="ok")
    cached = dspy.LM("standin/cached", engine=cached_engine, cache=True, num_retries=0)
    candidates = named("standin/candidates", Engine(raw="ok"))
    retrying = dspy.LM("standin/retried", engine=retried, cache=False, num_retries=1)
    recorded = recorder(peer, 1)

    # Memory only, so the test writes nothing to DSPy's disk cache.
    dspy.configure_cache(enable_disk_cache=False, enable_memory_cache=True)

    try:
        with serving(recorded):
            cached("the same prompt")
            cached("the same prompt")
            candidates("hi", n=3)
            retrying("hi")
    finally:
        dspy.configure_cache()

    made = [peer.made() for _ in range(4)]

    assert [(each.cache_hit, each.cost, each.usage is None) for each in made[:2]] == [
        (False, 0.0025, False),
        (True, 0.0025, True),
    ]
    assert [message.role for message in made[2].messages] == ["user", "assistant", "assistant", "assistant"]
    assert (made[3].model, made[3].outcome, len(retried.requests), replied(recorded)) == (
        "standin/retried",
        "completed",
        1,
        (0, 0),
    )


@pytest.mark.usefixtures("host_config")
def test_a_host_replacing_the_callbacks_still_has_its_calls_recorded_and_a_hooks_addition_outlives_the_call(
    peer: Peer,
) -> None:
    """The gem puts no callback in force: a call under no callbacks is recorded, and a hook's change to them lasts."""
    added = Meter()

    @dataclass
    class Appending(BaseCallback):
        """A host's settings hook that adds a callback to those in force as a call starts."""

        def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
            """Add the meter, once."""
            del call_id, instance, inputs

            if added not in dspy.settings.callbacks:
                dspy.settings.callbacks.append(added)

    model = named("standin/model", Engine(raw="ok"))
    recorded = recorder(peer, 1)

    dspy.configure(callbacks=[Appending()])

    with serving(recorded):
        with dspy.context(callbacks=[]):
            model("under no callbacks")

        model("under the host's")
        kept = added in dspy.settings.callbacks

    assert (kept, [peer.made().outcome for _ in range(2)], replied(recorded)) == (True, ["completed"] * 2, (0, 0))


def fresh(*arguments: str) -> dict[str, JsonValue]:
    """Run tests/support/fresh.py's case in a Python of its own, giving what it saw."""
    child = subprocess.run(
        [sys.executable, "-c", "from tests.support.fresh import main; main()", *arguments],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=True,
        timeout=WAIT * 3,
    )

    return cast("dict[str, JsonValue]", json.loads(child.stdout))


@pytest.mark.parametrize("order", ["before", "after"])
def test_tracers_patched_before_or_after_the_gem_leave_every_call_recorded_and_every_slot_back(order: str) -> None:
    """OpenInference's wrapper of LM's call and MLflow's callback, set before the gem installs or after it."""
    seen = fresh("tracers", order)

    assert seen == {"answer": "Paris", "counts": [0, 0], "lines": 4, "traced": 4, "spans": [4, 4], "free": True}


@pytest.mark.parametrize("order", ["before", "after"])
def test_a_tracer_patched_before_or_after_the_gem_leaves_an_lms_ledger_admitting_no_more_than_the_slots(
    order: str,
) -> None:
    """A tracer's wrapper set before the gem is framed too: 8 calls on 4 threads, 2 slots, the LM's own ledger at 2."""
    assert fresh("bounded", order) == {
        "answered": True,
        "admitted": 2,
        "answering": 2,
        "traced": 8,
        "lines": 8,
        "free": True,
    }


def test_a_coroutine_abandoned_on_a_closed_loop_is_recorded_failed_and_gives_its_slot_back(peer: Peer) -> None:
    """A loop stopped with a call in flight, then closed and collected: its call ends, failed, and frees its slot."""
    engine = Engine()
    model = dspy.LM("standin/model", engine=engine, async_engine=AsyncEngine(engine, delay=WAIT), cache=False)
    slots = Slots(1, DEADLINE)
    recorded = recorder(peer, 1, slots)
    abandoned = asyncio.new_event_loop()
    thread = threading.Thread(target=abandoned.run_forever, daemon=True)

    async def call() -> None:
        await model.acall("never answered")

    thread.start()

    with serving(recorded):
        asyncio.run_coroutine_threadsafe(call(), abandoned)

    wait_until(lambda: recorded.running() == 1)
    abandoned.call_soon_threadsafe(abandoned.stop)
    thread.join(WAIT)
    abandoned.close()
    del abandoned
    gc.collect()

    made = peer.made()

    assert made.error is not None
    assert (made.outcome, made.error.ancestry[0], free(slots, 1), recorded.running()) == (
        "failed",
        "GeneratorExit",
        True,
        0,
    )


def test_a_forked_child_writes_nothing_of_its_parents_request_and_records_its_own() -> None:
    """A host that forks inside a request: the child's call there passes through, and a request it serves is its own."""
    assert fresh("fork") == {
        "child": 0,
        "answered": True,
        "own": 1,
        "own_counts": [0, 0],
        "lines": 0,
        "counts": [0, 0],
    }


def test_two_servers_in_one_process_share_one_installation_and_each_records_its_own(
    peer: Peer,
    running: Start,
) -> None:
    """Installed once, from however many threads at once, each server's calls reach its own channel alone, once."""
    other = Peer.opened()
    installing = [threading.Thread(target=calls.install) for _ in range(4)]

    for thread in installing:
        thread.start()

    for thread in installing:
        thread.join(WAIT)

    running(Server(peer.channel, hosting=hosted(standin=lm(Engine(raw="Paris.")))))
    second = Server(other.channel, hosting=hosted(standin=lm(Engine(raw="Rome."))))
    serving_other = threading.Thread(target=second.run, daemon=True)

    serving_other.start()

    try:
        for each in (peer, other):
            each.send_json({"id": 1, "kind": "generate", "lm": {"host": "standin"}, "prompt": "?", "options": {}})

        replies = [each.reply() for each in (peer, other)]
    finally:
        other.end()
        serving_other.join(WAIT)
        shut(second)

    assert [reply.outputs for reply in replies if isinstance(reply, Generated)] == [["Paris."], ["Rome."]]
    assert [[made.messages[-1].text for made in each.calls(1)] for each in (peer, other)] == [["Paris."], ["Rome."]]


def test_an_lm_overriding_its_call_with_super_is_framed_and_lends_its_slot_to_its_guard(
    peer: Peer,
    running: Start,
) -> None:
    """An LM class whose own __call__ calls BaseLM's, as a host's metering LM does, still holds and lends a slot."""

    class Metered(dspy.LM):
        """An LM that counts its calls before DSPy makes each."""

        metered = 0

        def __call__(self, prompt: str | None = None, **options: object) -> list[str | dict[str, object] | None]:
            """Count the call, then make it."""
            Metered.metered += 1

            return super().__call__(prompt, **options)

    guard = named("standin/guard", Engine(raw="allowed"))
    task = Metered("standin/model", engine=Engine(answers={"answer": "Paris"}), cache=False, num_retries=0)

    task.callbacks.append(Guarding(guard))
    server = Server(peer.channel, threads=1, hosting=hosted(task=task))

    running(server)

    reply = peer.ask(asked(1, "task"))

    assert isinstance(reply, Completed)
    assert (models(peer, 1), Metered.metered, free(server.slots, 1)) == (["standin/guard", "standin/model"], 1, True)


def test_the_installation_refuses_a_dspy_whose_call_no_longer_reaches_the_mark_and_puts_it_back() -> None:
    """The self-test runs a call through the seams: one never reaching the mark refuses, DSPy and tracers as found."""
    assert fresh("moved") == {
        "refused": "DSPy 3.5.0's model calls do not pass dspy-rb's frame and mark as it relies on",
        "put_back": True,
        "installed": False,
    }
