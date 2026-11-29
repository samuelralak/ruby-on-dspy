"""Each model call's life at DSPy's two seams: a frame around the call holds its slot, a mark as it is sent counts it.

The DSPy 3.5.0 internals read here, to check at each bump (the self-test below runs them as the gem installs):
- BaseLM.__call__ and acall, each DSPy's callback layer around a body (clients/base_lm.py:181-229), the layer running
  every start hook before its try and every end hook in its finally (utils/callback.py:363-425), so a frame around it
  opens before the first hook and closes after the last, whatever a hook raises;
- the body importing execute or aexecute as it runs, inside the layer's try (clients/base_lm.py:206, 223), the one
  place a call is sent, its retries and candidates within it (clients/execution.py:488-546), no other module of DSPy's
  importing either: so a call reaches the mark once all its start hooks have run, and only then;
- DSPy's own DummyLM (utils/dummies.py:16), and a call that no host sees under no callbacks, no history and no usage
  tracker (clients/base_lm.py:19-31, clients/execution.py:549-551, utils/callback.py:368).
"""

import asyncio
import contextlib
import functools
import inspect
import os
import threading
from collections.abc import Awaitable, Callable, Iterator
from contextvars import ContextVar, Token
from dataclasses import dataclass, field
from typing import Final, Literal, cast

import dspy
from dspy.clients import execution
from dspy.clients.call_result import CallResult
from dspy.clients.execution import PreparedCall
from dspy.utils.callback import BaseCallback
from dspy.utils.dummies import DummyLM

from dspy_rb.server import facts, traffic
from dspy_rb.server.slots import Hold, Slot, Slots
from dspy_rb.server.traffic import Exchange
from dspy_rb.wire.channel import Channel

# The request's recorder, beside its exchange in DSPy's context, which ParallelExecutor copies into each worker.
KEY: Final = "dspy_rb_recorder"

# The self-test's calls: one sync, one async.
CHECKS: Final = 2

type Stage = Literal["hooks", "sent", "ended"]
type LMCall = Callable[..., object]
type LMACall = Callable[..., Awaitable[object]]
type Execute = Callable[[dspy.BaseLM, PreparedCall], CallResult]
type AExecute = Callable[[dspy.BaseLM, PreparedCall], Awaitable[CallResult]]

# Each seam as its owner, its name, and what it holds.
type Seams = tuple[tuple[object, str, object], ...]

# A class's own call or acall, by its class and name.
type Methods = tuple[tuple[type[dspy.BaseLM], str, LMCall], ...]


@dataclass(eq=False)
class _Frame:
    """A model call from before its first hook to after its last: its LM, its request, its hold, and how far it is."""

    lm: dspy.BaseLM
    recorder: facts.Recorder

    # Its hold on a slot, its own or joined; None when the host has none.
    hold: Hold | None = None
    stage: Stage = "hooks"

    def sends(self, lm: dspy.BaseLM, recorder: facts.Recorder) -> bool:
        """Whether a call reaching the mark is this frame's own."""
        return self.stage == "hooks" and self.lm is lm and self.recorder is recorder


@dataclass(eq=False)
class _Send:
    """A call at the mark: its request, its own frame or none, the hold it goes out on, its slot out, how it went."""

    recorder: facts.Recorder
    frame: _Frame | None
    hold: Hold | None = None
    out: Slot | None = None
    start: facts.Sent | None = None

    def go(self) -> None:
        """Put the call out on a slot no other call has out, then count it; else give back what it holds."""
        slots = self.recorder.slots

        try:
            _refuse(self.recorder.exchange)

            if slots is not None and self.hold is not None:
                self.out = slots.send(self.hold)

            self.start = self.recorder.sent()
        except BaseException:
            self._done()
            raise

    async def ago(self) -> None:
        """Put the call out as `go` does, waiting off the loop."""
        slots = self.recorder.slots

        try:
            _refuse(self.recorder.exchange)

            if slots is not None and self.hold is not None:
                self.out = await slots.asend(self.hold)

            self.start = self.recorder.sent()
        except BaseException:
            self._done()
            raise

    def ended(self, lm: dspy.BaseLM, call: PreparedCall, outcome: CallResult | BaseException) -> None:
        """Give back what the call held, then record it."""
        self._done()
        self.recorder.ended(self.start, lm, call, outcome)

    def _done(self) -> None:
        slots = self.recorder.slots

        if self.frame is not None:
            self.frame.stage = "ended"

        if slots is None:
            return

        if self.out is not None:
            slots.sent(self.out)

        # A call that reached no frame of its own held as a frame opened here would.
        if self.frame is None and self.hold is not None:
            slots.leave(self.hold)


@dataclass
class _Seams:
    """DSPy's two seams in this process: wrapped once, by the first server to run, and passed through once forked."""

    installed: bool = False

    # A forked child would write a request's lines to its parent's channel.
    forked: bool = False
    lock: threading.Lock = field(default_factory=threading.Lock)

    def fork(self) -> None:
        """Pass every call through in a forked child."""
        self.forked = True


SEAMS: Final = _Seams()
FRAME: Final[ContextVar[_Frame | None]] = ContextVar("dspy_rb_frame", default=None)


def install() -> None:
    """Wrap DSPy's two seams once in this process, then prove them with a call no host sees, or put them back."""
    with SEAMS.lock:
        if SEAMS.installed:
            return

        traced = _traced()
        found: Seams = (
            (dspy.BaseLM, "__call__", dspy.BaseLM.__call__),
            (dspy.BaseLM, "acall", dspy.BaseLM.acall),
            *traced,
            (execution, "execute", execution.execute),
            (execution, "aexecute", execution.aexecute),
        )

        _put(
            (
                (dspy.BaseLM, "__call__", _framed(dspy.BaseLM.__call__)),
                (dspy.BaseLM, "acall", _aframed(dspy.BaseLM.acall)),
                *((owner, name, _framing(name, method)) for owner, name, method in traced),
                (execution, "execute", _marked(execution.execute)),
                (execution, "aexecute", _amarked(execution.aexecute)),
            ),
        )

        try:
            _prove()
        except BaseException:
            _put(found)
            raise

        os.register_at_fork(after_in_child=SEAMS.fork)
        SEAMS.installed = True


def _traced() -> Methods:
    # A tracer set before the gem wraps a class's own call around BaseLM's, hiding BaseLM's frame from that class's
    # calls (OpenInference's, through wrapt): such a wrapper is framed too.
    ends = {name: inspect.unwrap(getattr(dspy.BaseLM, name)) for name in ("__call__", "acall")}

    return tuple(
        (owner, name, method)
        for owner in dict.fromkeys(_lineage(dspy.BaseLM))
        for name, end in ends.items()
        if (method := vars(owner).get(name)) is not None and inspect.unwrap(method) is end
    )


def _framing(name: str, method: LMCall) -> LMCall:
    return _framed(method) if name == "__call__" else _aframed(cast("LMACall", method))


def _lineage(cls: type[dspy.BaseLM]) -> Iterator[type[dspy.BaseLM]]:
    for subclass in cls.__subclasses__():
        yield subclass
        yield from _lineage(subclass)


def _put(seams: Seams) -> None:
    # A class's method and a module's function replaced in place, which no type checker types.
    for owner, name, value in seams:
        setattr(owner, name, value)


def current() -> facts.Recorder | None:
    """Give the recorder of the request whose DSPy code runs here, if any, and none in a forked child."""
    recorder = dspy.settings.get(KEY)

    return recorder if isinstance(recorder, facts.Recorder) and not SEAMS.forked else None


def _framed(call: LMCall) -> LMCall:
    @functools.wraps(call)
    def framed(lm: dspy.BaseLM, *args: object, **kwargs: object) -> object:
        # Bound as Python binds it on the LM: a tracer's wrapper (wrapt's) binds as a descriptor of its own.
        bound: LMCall = call.__get__(lm, type(lm))
        recorder = current()

        if recorder is None:
            return bound(*args, **kwargs)

        frame = _Frame(lm, recorder, _held(recorder))
        token = FRAME.set(frame)

        try:
            return bound(*args, **kwargs)
        finally:
            _closed(frame, token)

    return framed


def _aframed(acall: LMACall) -> LMACall:
    @functools.wraps(acall)
    async def aframed(lm: dspy.BaseLM, *args: object, **kwargs: object) -> object:
        bound: LMACall = acall.__get__(lm, type(lm))
        recorder = current()

        if recorder is None:
            return await bound(*args, **kwargs)

        frame = _Frame(lm, recorder, await _aheld(recorder))
        token = FRAME.set(frame)

        try:
            return await bound(*args, **kwargs)
        finally:
            _closed(frame, token)

    return aframed


def _marked(execute: Execute) -> Execute:
    @functools.wraps(execute)
    def marked(lm: dspy.BaseLM, call: PreparedCall) -> CallResult:
        recorder = current()

        if recorder is None:
            return execute(lm, call)

        send = _sending(lm, recorder)

        if send.frame is None:
            send.hold = _held(recorder)

        send.go()

        try:
            result = execute(lm, call)
        except BaseException as raised:
            send.ended(lm, call, raised)
            raise

        send.ended(lm, call, result)

        return result

    return marked


def _amarked(aexecute: AExecute) -> AExecute:
    @functools.wraps(aexecute)
    async def amarked(lm: dspy.BaseLM, call: PreparedCall) -> CallResult:
        recorder = current()

        if recorder is None:
            return await aexecute(lm, call)

        send = _sending(lm, recorder)

        if send.frame is None:
            send.hold = await _aheld(recorder)

        await send.ago()

        try:
            result = await aexecute(lm, call)
        except BaseException as raised:
            send.ended(lm, call, raised)
            raise

        send.ended(lm, call, result)

        return result

    return amarked


def _held(recorder: facts.Recorder) -> Hold | None:
    # Before any hook: no host hook runs for a stopped request's call, nor waits for a slot.
    _refuse(recorder.exchange)
    slots = recorder.slots

    if slots is None:
        return None

    joined = _joined(recorder, slots)

    return joined if joined is not None else _kept(slots.take(), recorder, slots)


async def _aheld(recorder: facts.Recorder) -> Hold | None:
    _refuse(recorder.exchange)
    slots = recorder.slots

    if slots is None:
        return None

    joined = _joined(recorder, slots)

    return joined if joined is not None else _kept(await slots.atake(), recorder, slots)


def _joined(recorder: facts.Recorder, slots: Slots) -> Hold | None:
    # The slot of the open frame of its request it was opened in, which a closed one shares no more.
    parent = FRAME.get()

    if parent is None or parent.recorder is not recorder or parent.hold is None:
        return None

    return slots.join(parent.hold)


def _kept(hold: Hold, recorder: facts.Recorder, slots: Slots) -> Hold:
    # Again once it has its slot, which it may have waited for while its request stopped.
    try:
        _refuse(recorder.exchange)
    except traffic.Halted:
        slots.leave(hold)
        raise

    return hold


def _closed(frame: _Frame, token: Token[_Frame | None]) -> None:
    slots = frame.recorder.slots

    # The slot first: a coroutine collected outside its task's context cannot reset the frame, and its slot comes back.
    if slots is not None and frame.hold is not None:
        slots.leave(frame.hold)

    # Raised for a coroutine closed outside its task's context, whose context went with it.
    with contextlib.suppress(ValueError):
        FRAME.reset(token)


def _sending(lm: dspy.BaseLM, recorder: facts.Recorder) -> _Send:
    frame = FRAME.get()

    if frame is not None and frame.sends(lm, recorder):
        frame.stage = "sent"

        return _Send(recorder, frame, frame.hold)

    # A call that reached no frame of its own, as one of an LM class bypassing BaseLM's, holds here as a frame would.
    return _Send(recorder, None)


def _refuse(exchange: Exchange) -> None:
    if exchange.stopped():
        raise traffic.Halted


@dataclass
class _Seen(BaseCallback):
    """The self-test's LM's own callback: how far the frame was as each hook ran."""

    stages: list[str] = field(default_factory=list[str])

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Note the frame's stage, or that there was none."""
        del call_id, instance, inputs
        self.stages.append(_stage())

    def on_lm_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None:
        """Note the frame's stage, or that there was none."""
        del call_id, outputs, exception
        self.stages.append(_stage())


def _stage() -> str:
    frame = FRAME.get()

    return "no frame" if frame is None else frame.stage


def _prove() -> None:
    # One call and one acall through the seams as wrapped: each opens one frame before its hooks, is counted at the
    # mark between them, and writes one line; none that a host sees.
    seen = _Seen()
    probe = DummyLM([{"answer": "ok"}, {"answer": "ok"}], adapter=dspy.ChatAdapter())
    requests, replies = os.pipe()

    # Its reply end read back through its request end, which never waits for a line that was not written.
    os.set_blocking(requests, False)
    channel = Channel.opened(requests, replies)
    recorder = facts.Recorder(channel, Exchange(1))
    unseen: dict[str, object] = {"callbacks": [], "disable_history": True, "usage_tracker": None, KEY: recorder}

    probe.callbacks.append(seen)

    # Through BaseLM's own call, since a tracer may have wrapped DummyLM's (OpenInference's does).
    async def acalled() -> None:
        with dspy.context(**unseen):
            await dspy.BaseLM.acall(probe, "dspy-rb's own check")

    try:
        with dspy.context(**unseen):
            dspy.BaseLM.__call__(probe, "dspy-rb's own check")

        # On a thread of its own, since the server's may already run a loop.
        awaiting = threading.Thread(target=asyncio.run, args=(acalled(),), name="dspy_rb-check")

        awaiting.start()
        awaiting.join()

        with recorder.settled() as counts:
            written = (channel.requests.read(65_536) or b"").count(b"\n")
    finally:
        channel.close()

    if seen.stages != ["hooks", "ended"] * CHECKS or counts != (0, 0) or written != CHECKS:
        message = (
            f"DSPy {dspy.__version__}'s model calls do not pass dspy-rb's frame and mark as it relies on: hooks saw "
            f"{seen.stages}, counts {counts}, {written} lines"
        )

        raise RuntimeError(message)
