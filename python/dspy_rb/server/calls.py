"""DSPy's seams: a model call adapted, checked, counted and recorded; a step's own LM kept through DSPy's reset."""

import asyncio
import functools
import os
import threading
from collections.abc import Awaitable, Callable
from dataclasses import dataclass, field
from pathlib import Path
from typing import Final

import dspy
from dspy.clients import execution
from dspy.clients.call_result import CallResult
from dspy.clients.execution import PreparedCall
from dspy.lm15 import ImagePart, Message, Request
from dspy.utils.dummies import DummyLM

from dspy_rb.server import adaptation, facts, standins
from dspy_rb.server.traffic import Exchange
from dspy_rb.wire.channel import Channel

# The request's recorder, beside its exchange in DSPy's context, which ParallelExecutor copies into each worker.
KEY: Final = "dspy_rb_recorder"

# The self-test's calls: one sync, one async.
CHECKS: Final = 2

REFUSED: Final = "text held DSPy's custom-type markers, so the call was not sent: remove the markers from the text"

type Prepare = Callable[..., PreparedCall]
type Execute = Callable[[dspy.BaseLM, PreparedCall], CallResult]
type AExecute = Callable[[dspy.BaseLM, PreparedCall], Awaitable[CallResult]]
type Snapshot = Callable[[Request], Request]

# Each seam as its owner, its name, and what it holds.
type Seams = tuple[tuple[object, str, object], ...]


@dataclass
class _Seams:
    """DSPy's seams in this process: wrapped once, by the first server to run."""

    installed: bool = False
    lock: threading.Lock = field(default_factory=threading.Lock)


SEAMS: Final = _Seams()


def install() -> None:
    """Wrap DSPy's seams once in this process, then prove a model call's with calls of its own, or put them back."""
    with SEAMS.lock:
        if SEAMS.installed:
            return

        found: Seams = (
            (execution, "prepare", execution.prepare),
            (execution, "execute", execution.execute),
            (execution, "aexecute", execution.aexecute),
            (execution, "snapshot_request", execution.snapshot_request),
            (dspy.Predict, "reset", dspy.Predict.reset),
        )
        marked: Seams = (
            (execution, "prepare", _adapted(execution.prepare)),
            (execution, "execute", _marked(execution.execute)),
            (execution, "aexecute", _amarked(execution.aexecute)),
            (execution, "snapshot_request", _checked(execution.snapshot_request)),
            (dspy.Predict, "reset", _keeping(dspy.Predict.reset)),
        )

        _put(marked)

        try:
            _prove()
        except BaseException:
            _put(found)
            raise

        SEAMS.installed = True


# A step's own LM, which Ruby built, kept through DSPy's reset (predict/predict.py:68-72), so optimizers tune on it.
def _keeping(reset: Callable[[dspy.Predict], None]) -> Callable[[dspy.Predict], None]:
    @functools.wraps(reset)
    def keeping(self: dspy.Predict) -> None:
        own = getattr(self, "lm", None)

        reset(self)

        if hasattr(own, standins.BUILT):
            self.lm = own

    return keeping


def _put(seams: Seams) -> None:
    # A module's function replaced in place, which no type checker types.
    for owner, name, value in seams:
        setattr(owner, name, value)


def current() -> facts.Recorder | None:
    """Give the recorder of the request whose DSPy code runs here, if any; none of one a forked child inherited."""
    recorder = dspy.settings.get(KEY)

    # A forked child would write its parent's request's lines to its parent's channel.
    return recorder if isinstance(recorder, facts.Recorder) and recorder.pid == os.getpid() else None


def _adapted(prepare: Prepare) -> Prepare:
    @functools.wraps(prepare)
    def adapted(lm: dspy.BaseLM, *args: object, **kwargs: object) -> PreparedCall:
        return adaptation.adapted(lm, prepare(lm, *args, **kwargs))

    return adapted


def _marked(execute: Execute) -> Execute:
    @functools.wraps(execute)
    def marked(lm: dspy.BaseLM, call: PreparedCall) -> CallResult:
        recorder = current()

        if recorder is None:
            return adaptation.noted(call, execute(lm, call))

        start = recorder.sent(lm, call)

        try:
            result = adaptation.noted(call, execute(lm, call))
        except BaseException as raised:
            recorder.ended(start, lm, call, raised)
            raise

        recorder.ended(start, lm, call, result)

        return result

    return marked


def _amarked(aexecute: AExecute) -> AExecute:
    @functools.wraps(aexecute)
    async def amarked(lm: dspy.BaseLM, call: PreparedCall) -> CallResult:
        recorder = current()

        if recorder is None:
            return adaptation.noted(call, await aexecute(lm, call))

        # Ruby's gates are asked from a sync call alone, which every request of Ruby's makes: this one goes unsent.
        if recorder.gate is not None:
            message = "ruby-on-dspy asks a model call's gates only from a sync call, so this async call was not sent"

            raise RuntimeError(message)

        start = recorder.sent(lm, call)

        try:
            result = adaptation.noted(call, await aexecute(lm, call))
        except BaseException as raised:
            recorder.ended(start, lm, call, raised)
            raise

        recorder.ended(start, lm, call, result)

        return result

    return amarked


def _checked(snapshot: Snapshot) -> Snapshot:
    @functools.wraps(snapshot)
    def checked(request: Request) -> Request:
        system = request.system if isinstance(request.system, tuple) else ()

        if _unmade(system) or any(_unmade(message.parts) for message in request.messages):
            raise PermissionError(REFUSED)

        return snapshot(request)

    return checked


def _unmade(parts: tuple[object, ...]) -> bool:
    # A media part in a form DSPy's own types never make, a tool result's own parts included.
    return any(getattr(part, "path", None) is not None or _unmade(getattr(part, "content", ())) for part in parts)


def _prove() -> None:
    # A call and an acall through BaseLM's own (clients/base_lm.py:206, 223), each counted as prepared and as one line.
    probe = DummyLM([{"answer": "ok"}, {"answer": "ok"}], adapter=dspy.ChatAdapter())
    prepared: list[PreparedCall] = []
    adapting: Prepare = execution.prepare
    requests, replies = os.pipe()

    def counted(lm: dspy.BaseLM, *args: object, **kwargs: object) -> PreparedCall:
        prepared.append(adapting(lm, *args, **kwargs))
        return prepared[-1]

    # Its reply end read back through its request end, which never waits for a line that was not written.
    os.set_blocking(requests, False)
    channel = Channel.opened(requests, replies)
    recorder = facts.Recorder(channel, Exchange(1))
    unseen: dict[str, object] = {"callbacks": [], "disable_history": True, "usage_tracker": None, KEY: recorder}

    async def acalled() -> None:
        with dspy.context(**unseen):
            await dspy.BaseLM.acall(probe, "ruby-on-dspy's own check")

    _put(((execution, "prepare", counted),))

    try:
        with dspy.context(**unseen):
            dspy.BaseLM.__call__(probe, "ruby-on-dspy's own check")

        # On a thread of its own, since the server's may already run a loop.
        awaiting = threading.Thread(target=asyncio.run, args=(acalled(),), name="dspy_rb-check")

        awaiting.start()
        awaiting.join()

        with recorder.settled() as counts:
            written = (channel.requests.read(65_536) or b"").count(b"\n")
    finally:
        _put(((execution, "prepare", adapting),))
        channel.close()

    if counts != (0, 0) or written != CHECKS or len(prepared) != CHECKS:
        message = (
            f"DSPy {dspy.__version__}'s model calls do not pass ruby-on-dspy's mark as it relies on: counts {counts}, "
            f"{written} lines, {len(prepared)} prepared"
        )

        raise RuntimeError(message)

    _prove_checked(probe)


def _prove_checked(probe: DummyLM) -> None:
    # A part in a form DSPy's types never make, refused before DSPy's snapshot takes it.
    request = Request(model=probe.model, messages=(Message.user([ImagePart(path=Path(os.devnull, "check"))]),))

    try:
        execution.prepare(probe, request, {})
    except OSError as raised:
        if raised.args == (REFUSED,):
            return

    message = f"DSPy {dspy.__version__}'s requests do not pass ruby-on-dspy's check as it relies on"

    raise RuntimeError(message)
