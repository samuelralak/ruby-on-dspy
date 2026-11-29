"""What a test runs in a Python of its own, where the gem is not yet installed: `python -c` it, the case its argument.

Each case prints one JSON line of what it saw. The tracers stand in for those that patch DSPy as they are set up:
OpenInference's DSPyInstrumentor, which LangFuse's DSPy tracing uses, sets a wrapper of `LM.__call__`, `LM.acall`,
`DummyLM.__call__` and `DummyLM.acall` on each class (`_instrument`, through wrapt's `wrap_object`, which finds the
method through the class's MRO and sets the wrapper on the class named); MLflow's DSPy autolog adds a callback to
DSPy's settings (`dspy.settings.configure(callbacks=[*dspy.settings.callbacks, MlflowCallback()])`).
"""

import asyncio
import contextvars
import functools
import json
import os
import sys
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field

import dspy
from dspy.clients import execution
from dspy.utils.callback import BaseCallback
from dspy.utils.dummies import DummyLM

from dspy_rb.server import calls, facts
from dspy_rb.server.slots import Slots
from dspy_rb.server.traffic import Exchange
from dspy_rb.wire.channel import Channel
from tests.support.bounds import WAIT
from tests.support.engine import AsyncEngine, Engine, Ledger, Paced
from tests.support.guarding_host import Guarding
from tests.support.recording import replied, serving

# The host's deadline: short, so a slot lost fails a call at once.
DEADLINE = 0.5

# The ledger's layout: calls on more threads than the host's slots.
SLOTS = 2
THREADS = 4
CALLS = 8


@dataclass
class Spans(BaseCallback):
    """MLflow's way: a callback in DSPy's settings, opening a span as each call starts and closing it as it ends."""

    opened: int = 0
    closed: int = 0

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Open a span."""
        del call_id, instance, inputs
        self.opened += 1

    def on_lm_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None:
        """Close the span."""
        del call_id, outputs, exception
        self.closed += 1


@dataclass
class Traced:
    """OpenInference's way: a wrapper of a class's own call, counting the calls it saw."""

    seen: list[str] = field(default_factory=list[str])

    def patch(self) -> None:
        """Wrap each method as OpenInference does, the one found through the class's MRO set on the class itself."""
        for owner in (dspy.LM, DummyLM):
            for name in ("__call__", "acall"):
                setattr(owner, name, self._wrapped(name, getattr(owner, name)))

    def _wrapped(self, name: str, method: Callable[..., object]) -> Callable[..., object]:
        @functools.wraps(method)
        def traced(*args: object, **kwargs: object) -> object:
            self.seen.append(name)
            return method(*args, **kwargs)

        return traced


def tracers(order: str) -> dict[str, object]:
    """Patch DSPy as both tracers do, before the gem installs or after, then serve calls on a host of one slot."""
    traced, spans = Traced(), Spans()

    if order == "before":
        traced.patch()

    dspy.configure(callbacks=[*dspy.settings.callbacks, spans])
    recorder, lines = _recorder(Slots.of(1, DEADLINE))

    if order == "after":
        traced.patch()

    guard = dspy.LM("standin/guard", engine=Engine(raw="allowed"), cache=False, num_retries=0)
    engine = Engine(answers={"answer": "Paris"})
    task = dspy.LM("standin/task", engine=engine, async_engine=AsyncEngine(engine), cache=False, num_retries=0)

    task.callbacks.append(Guarding(guard))

    with serving(recorder), dspy.context(adapter=dspy.ChatAdapter()):
        answer = dspy.Predict("question -> answer")(question="Capital of France?", lm=task).answer

        asyncio.run(_asked(task))

    counts = replied(recorder)

    return {
        "answer": answer,
        "counts": list(counts),
        "lines": lines(),
        "traced": len(traced.seen),
        "spans": [spans.opened, spans.closed],
        "free": recorder.slots is not None and recorder.slots.free == 1,
    }


async def _asked(model: dspy.BaseLM) -> None:
    await model.acall("Capital of France?")


def bounded(order: str) -> dict[str, object]:
    """Patch LM's call as OpenInference does, before the gem or after, then make calls an LM's own ledger admits."""
    traced = Traced()

    if order == "before":
        traced.patch()

    recorder, lines = _recorder(Slots.of(SLOTS, WAIT))

    if order == "after":
        traced.patch()

    ledger, engine = Ledger(), Paced(raw="ok", pause=0.1)
    task = dspy.LM("standin/task", engine=engine, cache=False, num_retries=0, callbacks=[ledger])

    # Each worker in the request's context, as ParallelExecutor's are.
    with serving(recorder), ThreadPoolExecutor(THREADS) as workers:
        made = [workers.submit(contextvars.copy_context().run, task, f"Question {each}?") for each in range(CALLS)]

    return {
        "answered": [each.result() for each in made] == [["ok"]] * CALLS,
        "admitted": ledger.most,
        "answering": engine.gauge.most,
        "traced": len(traced.seen),
        "lines": lines(),
        "free": recorder.slots is not None and recorder.slots.free == SLOTS,
    }


def forked() -> dict[str, object]:
    """Fork inside a request, the child calling there, then in a request of its own: what each channel heard."""
    recorder, lines = _recorder(None)
    model = dspy.LM("standin/model", engine=Engine(raw="ok"), cache=False, num_retries=0)
    heard, telling = os.pipe()
    child = None

    with serving(recorder):
        child = os.fork()

        if child == 0:
            os.write(telling, json.dumps(_served(model)).encode())
            os._exit(0)

    os.close(telling)
    _, status = os.waitpid(child, 0)

    with os.fdopen(heard) as told:
        seen = json.loads(told.read())

    return {"child": os.waitstatus_to_exitcode(status), **seen, "lines": lines(), "counts": list(replied(recorder))}


def _served(model: dspy.LM) -> dict[str, object]:
    # In the child: a call in the request it inherited, then one in a request it serves on a channel of its own.
    inherited = model("in the parent's request")
    recorder, lines = _recorder(Slots.of(1, DEADLINE))

    with serving(recorder):
        own = model("in the child's own request")

    return {"answered": inherited == own == ["ok"], "own": lines(), "own_counts": list(replied(recorder))}


def moved() -> dict[str, object]:
    """Install on a DSPy whose call no longer looks the send point up as it runs, a tracer's wrappers set before it."""
    original, sent = dspy.BaseLM.__call__, execution.execute

    def bound(lm: dspy.BaseLM, prompt: str) -> object:
        # The send point as it was found once, not looked up at the call: the mark would never see a call.
        return sent(lm, execution.prepare(lm, prompt, {}))

    setattr(dspy.BaseLM, "__call__", bound)  # noqa: B010 - a method replaced, which no type checker types.
    Traced().patch()
    wrappers = {(owner, name): vars(owner)[name] for owner in (dspy.LM, DummyLM) for name in ("__call__", "acall")}

    try:
        calls.install()
    except RuntimeError as refused:
        found = vars(dspy.BaseLM)["__call__"] is bound and execution.execute is sent

        return {
            "refused": str(refused).split(":", 1)[0],
            "put_back": found and all(vars(owner)[name] is each for (owner, name), each in wrappers.items()),
            "installed": calls.SEAMS.installed,
        }
    finally:
        setattr(dspy.BaseLM, "__call__", original)  # noqa: B010 - as above.

    return {"refused": None}


def _recorder(slots: Slots | None) -> tuple[facts.Recorder, Callable[[], int]]:
    # A recorder on a pipe the case reads back, counting the lines it holds, the gem installed as a server would.
    requests, replies = os.pipe()

    os.set_blocking(requests, False)
    channel = Channel.opened(requests, replies)

    calls.install()

    def lines() -> int:
        return (channel.requests.read(1_000_000) or b"").count(b"\n")

    return facts.Recorder(channel, Exchange(1), slots=slots), lines


def main() -> None:
    """Run the case named by the first argument, printing what it saw."""
    case = sys.argv[1]
    seen = {
        "tracers": lambda: tracers(sys.argv[2]),
        "bounded": lambda: bounded(sys.argv[2]),
        "fork": forked,
        "moved": moved,
    }[case]()

    sys.stdout.write(json.dumps(seen) + "\n")
