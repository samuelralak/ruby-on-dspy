"""The mark: each model call counted once it goes out, and recorded once as it ends."""

import asyncio
import json
import os
import subprocess
import sys
import threading
from collections.abc import Coroutine, Iterator
from dataclasses import dataclass
from pathlib import Path
from typing import Final, cast

import dspy
import pytest
from dspy.clients import execution
from dspy.lm15 import ImagePart, Message, RateLimitError, Request, Response
from dspy.utils.callback import BaseCallback

from dspy_rb.server import build, calls, standins
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire.shapes import LM, Field, JsonValue, PendingCall, Predictor
from tests.support.bounds import WAIT, wait_until
from tests.support.engine import AsyncEngine, AsyncPaced, Engine, Paced
from tests.support.peer import Peer
from tests.support.recording import recorder, replied, serving

ROOT = Path(__file__).resolve().parents[3]

# Long enough for a line that is due to have come.
QUIET: Final = 0.3

# The calls a program makes through to_thread, asyncify and streamify.
WRAPPED: Final = 3


def named(name: str, engine: Engine, *callbacks: BaseCallback) -> dspy.LM:
    """Make an LM named `name` on `engine`, sync and async, uncached and without retries, with its own callbacks."""
    async_engine = AsyncPaced(engine) if isinstance(engine, Paced) else AsyncEngine(engine)

    return dspy.LM(
        name,
        engine=engine,
        async_engine=async_engine,
        cache=False,
        num_retries=0,
        callbacks=list(callbacks),
    )


@pytest.fixture
def loop() -> Iterator[asyncio.AbstractEventLoop]:
    """Give a long-lived event loop on a thread of its own, stopped and closed after the test."""
    running = asyncio.new_event_loop()
    thread = threading.Thread(target=running.run_forever, daemon=True)

    thread.start()
    yield running
    running.call_soon_threadsafe(running.stop)
    thread.join(WAIT)
    running.close()


def on(loop: asyncio.AbstractEventLoop, body: Coroutine[object, object, object]) -> None:
    """Run `body` on `loop` in this thread's context, waiting within a bound."""
    asyncio.run_coroutine_threadsafe(body, loop).result(WAIT)


def test_a_call_in_its_start_hooks_as_its_request_replies_is_never_sent(peer: Peer) -> None:
    """The mark counts a call only under the reply's lock, so one that reaches it after the reply is never sent."""
    hold, holding = threading.Event(), threading.Event()
    engine = Engine(raw="ok")

    class Holding(BaseCallback):
        """Holds the call in its start, before it reaches the mark, until the test lets it go."""

        def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
            """Hold the call."""
            del call_id, instance, inputs
            holding.set()
            hold.wait(WAIT)

    model = named("standin/model", engine, Holding())
    recorded = recorder(peer, 1)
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


def test_a_gated_requests_call_asks_its_gate_with_the_lm_it_goes_to_before_it_counts_or_goes(peer: Peer) -> None:
    engine = Engine(raw="Paris.")
    recorded = recorder(peer, 1)
    model = named("standin/model", engine)
    asked: list[tuple[PendingCall, dspy.BaseLM, int, int]] = []

    def gate(pending: PendingCall, lm: dspy.BaseLM) -> None:
        asked.append((pending, lm, recorded.running(), len(engine.requests)))

    recorded.gate = gate

    with serving(recorded):
        model("What is the capital of France?", n=2)

    [(pending, lm, running, sent)] = asked
    made = peer.made()

    assert (lm is model, running, sent, len(engine.requests)) == (True, 0, 0, 2)
    assert (pending.id, pending.component, pending.model, pending.n) == (made.id, None, "standin/model", 2)
    assert pending.messages == made.messages[:1]
    assert pending.settings == made.settings


def test_a_call_its_gate_refuses_is_never_counted_nor_sent(peer: Peer) -> None:
    engine = Engine(raw="Paris.")
    recorded = recorder(peer, 1)

    def gate(pending: PendingCall, lm: dspy.BaseLM) -> None:
        del pending, lm
        message = "over budget"

        raise PermissionError(message)

    recorded.gate = gate

    with serving(recorded), pytest.raises(PermissionError, match="over budget"):
        named("standin/model", engine)("What is the capital of France?")

    assert (engine.requests, replied(recorded)) == ([], (0, 0))

    with pytest.raises(TimeoutError):
        peer.line(QUIET)


def test_an_async_call_of_a_gated_request_is_refused_unsent(peer: Peer, loop: asyncio.AbstractEventLoop) -> None:
    engine = Engine(raw="Paris.")
    recorded = recorder(peer, 1)
    asked: list[PendingCall] = []
    model = named("standin/model", engine)

    recorded.gate = lambda pending, _: asked.append(pending)

    async def run() -> None:
        await model.acall("What is the capital of France?")

    with serving(recorded), pytest.raises(RuntimeError, match="only from a sync call"):
        on(loop, run())

    assert (asked, engine.requests, replied(recorded)) == ([], [], (0, 0))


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


def fresh(case: str) -> dict[str, JsonValue]:
    """Run tests/support/fresh.py's case in a Python of its own, giving what it saw."""
    child = subprocess.run(
        [sys.executable, "-c", "from tests.support.fresh import main; main()", case],
        cwd=ROOT,
        capture_output=True,
        text=True,
        check=True,
        timeout=WAIT * 3,
    )

    return cast("dict[str, JsonValue]", json.loads(child.stdout))


def test_a_forked_child_writes_nothing_of_its_parents_request_and_records_its_own() -> None:
    """A fork inside a request: the child's call there passes through, and a request it serves is its own."""
    assert fresh("fork") == {
        "child": 0,
        "answered": True,
        "own": 1,
        "own_counts": [0, 0],
        "lines": 0,
        "counts": [0, 0],
    }


@pytest.mark.parametrize("case", ["moved", "unprepared"])
def test_the_installation_refuses_a_dspy_whose_call_no_longer_reaches_a_seam_and_puts_it_back(case: str) -> None:
    """The self-test runs a call through its prepare and its mark: one missing either refuses, DSPy left as found."""
    assert fresh(case) == {
        "refused": "DSPy 3.5.0's model calls do not pass ruby-on-dspy's mark as it relies on",
        "put_back": True,
        "installed": False,
    }


def test_the_installation_refuses_a_dspy_whose_request_is_taken_before_the_check_and_puts_it_back() -> None:
    """The self-test prepares a request the check refuses: one taken before the check refuses, DSPy left as found."""
    assert fresh("unchecked") == {
        "refused": "DSPy 3.5.0's requests do not pass ruby-on-dspy's check as it relies on",
        "put_back": True,
        "installed": False,
    }


def test_a_media_part_dspys_own_types_never_make_is_refused_wherever_it_is() -> None:
    """In the system's parts, a message's or a tool result's; parts in the forms DSPy's types make go as they were."""
    calls.install()
    model = named("standin/model", Engine(raw="ok"))
    unmade = ImagePart(path=Path(os.devnull, "image.png"))
    requests = [
        Request(model=model.model, messages=(Message.user("Hello."),), system=(unmade,)),
        Request(model=model.model, messages=(Message.user([unmade]),)),
        Request(model=model.model, messages=(Message.tool("t", [unmade]),)),
    ]

    for request in requests:
        with pytest.raises(PermissionError, match="custom-type markers"):
            execution.prepare(model, request, {})

    made = Message.user([ImagePart(url="https://example.com/a.png"), ImagePart(data="aGk=")])
    request = Request(model=model.model, messages=(made,))

    assert execution.prepare(model, request, {}).request is request


def test_a_step_keeps_the_lm_ruby_built_through_dspys_reset_and_any_other_is_reset_as_dspy_does(ruby: Ruby) -> None:
    """The copies DSPy's optimizers start from, reset (primitives/base_module.py:148-155), keep a step's own LM."""
    calls.install()

    fields = [Field(name="question", role="input"), Field(name="answer", role="output")]
    own = build.predictor(Predictor(kind="predict", fields=fields, lm=LM(model="openai/m", options={})), ruby)
    plain = dspy.Predict("question -> answer")

    plain.lm = dspy.LM("openai/m")
    copy = own.module.reset_copy()

    plain.reset()

    # DSPy's copy copies the LM too, so it is matched by what Ruby built it from.
    kept = getattr(copy.named_predictors()[0][1].lm, standins.BUILT)[0]

    assert [kept, plain.lm] == [getattr(own.leaf.lm, standins.BUILT)[0], None]
