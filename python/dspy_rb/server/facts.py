"""What DSPy tells Ruby, read from DSPy's own objects and records.

The DSPy 3.5.0 and LiteLLM 1.111.0 internals read here, to check at each bump (stubtest covers python/typings/):
- caller_modules' innermost Predict (primitives/module.py:92-101), and with none, a direct call's history entry in its
  LM's own history, its request built after the call starts (clients/base_lm.py:28-31, 181-209,
  clients/execution.py:94-131), read here and in serve.py;
- a history entry's keys, its cost and cost_details among them (clients/base_lm.py:19-31, clients/execution.py:558-573,
  clients/costs.py);
- request.config and history_messages (_vendor/lm15/types.py:2000-2040, clients/lm15_boundary.py:160-170);
- on_lm_end firing for a failed call (utils/callback.py:107-135, 395-420);
- start hooks run before the call's try, each caught as Exception, so the gate's BaseException, raised first, stops a
  call with no later hook's start left open (utils/callback.py:333-337, 406-414), read in gate.py and here;
- an instance's own callbacks run after the settings' (utils/callback.py:360), so the recorder is the last of its
  request's start hooks, not of an LM's own, read in gate.py and here;
- a module's end hooks run in a finally, whatever it raised (utils/callback.py:415-420), a call runs on its caller's
  thread, and the active call id a start hook reads names the call it is made in, DSPy making the new call active only
  after its start hooks (:406-410) and binding the caller's into ParallelExecutor's workers (utils/parallelizer.py:72,
  utils/callback_context.py:12-22), by which the recorder lets go a start a stop left open;
- dspy.context keeping any key (dsp/utils/settings.py:254-256), and ParallelExecutor copying the overrides into each
  worker by reference (utils/parallelizer.py:150-155), which carry each request's exchange, read in traffic.py;
- ParallelExecutor resubmitting stragglers and returning with shutdown(wait=False) while copies still run
  (utils/parallelizer.py:233-258), on which the gate's "nothing after the reply" rests (gate.py, serve.py);
- a cached result's empty usage (clients/call_result.py:69-87, 97, 113-117);
- toDict, Reasoning, Example's base, items and input keys, and a Predict's demos, read in conversion.py and build.py
  (primitives/example.py:91-126, 198-210, 252, 330-358, adapters/types/reasoning.py:10-17, predict/predict.py:156);
- Tool's reading of a function (adapters/types/tool.py:148-190), and its parsing of the model's arguments before the
  call (:192-223, 284-286), read in standins.py;
- ReAct's one Predict at `react`, its writing of the signature's text into its own, its tools table, its History, its
  termination reasons and the error text it shows the model (predict/react.py:52-137, 176, 245-251), read in build.py;
- the adapters' native tool calls (adapters/base.py:113-158, 178-240; json_adapter.py:47; utils.py:29) and the
  Responses choice (clients/backend_selection.py:76), which the parity harness's stand-in provider answers;
- Evaluate's options, its call's overrides, its results and its metric's name (evaluate/evaluate.py:71-229),
  and ParallelExecutor's num_threads default (utils/parallelizer.py:50), read in evaluation.py and standins.py;
- the built-in metrics' options and their modules' judges (evaluate/metrics.py:285, 320,
  evaluate/auto_evaluation.py:42-123, datasets/gsm8k.py:79), and MATH's metric reading nothing of its dataset
  (datasets/math.py:27-33), read in evaluation.py;
- the datasets' options and splits, the DataLoader's loaders and the tuples they take, and its draws on Python's global
  random, a seeded split's through random.seed and random.shuffle alone (datasets/dataset.py:12-77,
  dataloader.py:16-200, hotpotqa.py, gsm8k.py, math.py, colors.py), read in data.py;
- raw and cleandoc instructions (signatures/signature.py:196, 223-225, 277-305, 359, 507; gepa_utils.py:219-221);
- make_signature and Predict's signature (signatures/signature.py:41-52, predict/predict.py:63);
- ChainOfThought's rationale_field_type and leaf (predict/chain_of_thought.py:37-55);
- history settings and num_threads (dsp/utils/settings.py:15-39);
- the history's bounds, trimmed by an unlocked check and pop (clients/base_lm.py:12-31);
- named_predictors (primitives/base_module.py:24-64), mirrored in Ruby's DSPyRb::Module;
- the exception tree and is_retryable_lm_error (utils/exceptions.py:9-302), mirrored in lib/dspy_rb/errors.rb.
"""

import logging
import re
import threading
import time
from collections.abc import Callable, Generator
from contextlib import contextmanager
from dataclasses import dataclass, field
from typing import Final, NotRequired, TypedDict, cast, override

import dspy
from dspy.clients import base_lm
from dspy.clients.call_result import usage_dict
from dspy.clients.lm15_boundary import history_messages
from dspy.lm15 import Request, Response
from dspy.utils.callback import ACTIVE_CALL_ID, BaseCallback

from dspy_rb.server.gate import Gate
from dspy_rb.server.pulse import Pulse
from dspy_rb.server.traffic import Exchange
from dspy_rb.values import Mismatch
from dspy_rb.wire import lines
from dspy_rb.wire.channel import Channel
from dspy_rb.wire.shapes import KEY_LIKE, Call, Failure, JsonValue, Message, Progress, Settings, Stop, Usage

MESSAGE_LIMIT: Final = 500
LOGGER: Final = logging.getLogger(__name__)

# Records must never hold a key, and a provider's message may echo one.
SECRET_START: Final = re.compile(r"(?i)authori[sz]ation|x-(?:goog-)?api-key|api[-_ ]?key|bearer|secret|password|cookie")

# Ruby's rule for what looks like a key (DSPyRb::Secrets::KEY_LIKE), carried in the wire's definition.
KEYS: Final = re.compile(KEY_LIKE)


class _Details(TypedDict, total=False):
    cached_tokens: int
    cache_creation_tokens: int
    reasoning_tokens: int


class _Usage(TypedDict, total=False):
    """A cached reply's counts are empty."""

    prompt_tokens: int
    completion_tokens: int
    prompt_tokens_details: _Details | None
    completion_tokens_details: _Details | None


class _Output(TypedDict, total=False):
    text: str | None
    reasoning_content: str


class _Entry(TypedDict):
    request: Request
    response: Response | tuple[Response, ...]
    outputs: list[str | _Output]
    usage: _Usage
    response_model: str | None
    cost: float | None

    # Set only when DSPy has details to give (clients/execution.py:565-566).
    cost_details: NotRequired[dict[str, JsonValue]]


class _Part(TypedDict, total=False):
    text: str


class _Record(TypedDict):
    role: str
    content: str | list[_Part]


@dataclass(frozen=True)
class _Start:
    model: str

    # None for a direct call, which no Predict makes.
    leaf: dspy.Predict | None

    # Where DSPy puts the call's history entry: its leaf's, else its LM's own (clients/base_lm.py:28-31).
    history: list[dict[str, object]]
    request: Request | None
    at: float


@dataclass(frozen=True)
class _Open:
    thread: threading.Thread

    # The call DSPy has active as the start hooks run: the module the call is made in, also for a call a host's hook
    # makes inside another's start, since DSPy makes the new call active only after them (utils/callback.py:406-410).
    within: str | None

    # None for a start that could not be read.
    start: _Start | None


@dataclass
class Recorder(BaseCallback):
    """One request's model calls, each written to Ruby as it ends, and counts of those it could not record."""

    channel: Channel
    exchange: Exchange

    # The last of its request's start hooks, it claims for each call the permit the gate took, which the gate gives back
    # at its end. An LM's own callbacks start after it (utils/callback.py:360), as do any added during the request.
    gate: Gate | None = None

    # Watches its calls while they run, so Python writes Ruby the alive line while Ruby waits for their progress.
    pulse: Pulse | None = None

    _started: dict[str, _Open] = field(init=False, default_factory=dict[str, _Open])

    # Calls let go once they could no longer end, counted unrecorded, so an end of one is never counted again.
    _retired: set[str] = field(init=False, default_factory=set[str])
    _failed: int = field(init=False, default=0)

    # Held while a call is written and while the reply is: each call is before the reply, or counted running in it.
    _lock: threading.Lock = field(init=False, default_factory=threading.Lock)

    @contextmanager
    def settled(self) -> Generator[tuple[int, int]]:
        """Hold still, for the reply, the counts of the calls not recorded and of those still running."""
        replying = threading.current_thread()

        with self._lock:
            # DSPy runs a call on its caller's thread, so a start the reply's thread or an ended thread left open, as a
            # host's stop in a hook leaves it (utils/callback.py:406-414), never ends; only other threads' run on.
            self._retire(lambda each: each.thread is replying or not each.thread.is_alive())

            yield self._failed, len(self._started)

    def running(self) -> int:
        """Count the calls still running, those whose thread has ended let go first, as the pulse asks at each beat."""
        with self._lock:
            self._retire(lambda each: not each.thread.is_alive())

            return len(self._started)

    # DSPy only logs a callback's error (utils/callback.py:333-356), so each handler keeps its own and counts the call.
    @override
    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Note what a model call was sent, and when; a fault leaves the call to be counted as it ends."""
        start = None

        try:
            prompt = inputs.get("prompt")
            leaf = _leaf()
            start = _Start(
                model=instance.model,
                leaf=leaf,
                history=instance.history if leaf is None else leaf.history,
                request=prompt if isinstance(prompt, Request) else None,
                at=time.monotonic(),
            )
        except Exception:
            LOGGER.exception("dspy-rb could not read a model call's start; the reply counts it unrecorded")

        opened = _Open(thread=threading.current_thread(), within=ACTIVE_CALL_ID.get(), start=start)

        with self._lock:
            self._started[call_id] = opened

        if self.pulse is not None:
            self.pulse.watch(self)

        if self.gate is not None:
            self.gate.claim(call_id)

    @override
    def on_lm_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None:
        """Write the call to Ruby as it ended: what came back and what it cost, or how it failed; else count it."""
        with self._lock:
            if call_id in self._retired:
                self._retired.discard(call_id)
                return

            opened = self._started.pop(call_id, None)

            self._report(None if opened is None else opened.start, outputs, exception)

    # DSPy ends a module in a finally, whatever it raised (utils/callback.py:415-420), so on an evaluate's thread this
    # comes before a stop reaches the thread that replies, while the thread itself lives on.
    @override
    def on_module_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None:
        """Let go any call the module that has ended left open on its thread, as a stop in the call's start does."""
        thread = threading.current_thread()

        with self._lock:
            # Its own calls alone: a host's hook may run a module inside a call yet to be made, and a module's id is
            # bound into the workers it runs calls on (utils/parallelizer.py:72), where they may outlive it.
            self._retire(lambda each: each.within == call_id and each.thread is thread)

    def _retire(self, over: Callable[[_Open], bool]) -> None:
        # Held under the lock: each open call `over` says can no longer end, counted unrecorded.
        for call in [call for call, each in self._started.items() if over(each)]:
            del self._started[call]
            self._retired.add(call)
            self._failed += 1

    def _report(self, start: _Start | None, outputs: object, exception: BaseException | None) -> None:
        # Its start was never read, and said so as it failed.
        if start is None:
            self._failed += 1
            return

        try:
            call = self._call(start, outputs, exception)
        except Exception:
            self._failed += 1
            LOGGER.exception("dspy-rb could not read a model call's facts; the reply counts it unrecorded")
            return

        line = lines.line(Progress(id=self.exchange.request, call=call))

        if isinstance(line, Mismatch):
            self._failed += 1
            LOGGER.error("dspy-rb could not record a model call (%s); the reply counts it unrecorded", line)
            return

        self.channel.write(line)

    def _call(self, start: _Start, outputs: object, exception: BaseException | None) -> Call:
        entry = None if exception is not None else _entry(start.history, outputs)

        # A direct call's prompt is a string, and DSPy builds its request after the call starts: its entry holds it.
        request = start.request if start.request is not None or entry is None else entry["request"]
        sent = [] if request is None else _messages(request)

        return Call(
            component=self.exchange.component_of(start.leaf),
            instruction=None if start.leaf is None else instruction(start.leaf),
            model=start.model,
            response_model=None if entry is None else entry["response_model"],
            messages=sent if entry is None else [*sent, *_reply(entry["outputs"])],
            usage=None if entry is None else _usage(entry["usage"]),
            settings=_settings(request),
            cache_hit=entry is not None and _cache_hit(entry),
            duration_ms=round((time.monotonic() - start.at) * 1000),
            outcome="completed" if exception is None else "failed",
            error=None if exception is None else failure(exception),
            cost=None if entry is None else entry["cost"],
            cost_details=None if entry is None else entry.get("cost_details"),
        )


def instruction(leaf: dspy.Predict) -> str:
    """Read the raw text `leaf` holds, which DSPy sets to its default when none was given."""
    return cast("str", leaf.signature.__doc__)


def keep_history(calls: int) -> None:
    """Bound DSPy's global history to `calls` entries: what `calls` threads at once need, and the fewest they allow."""
    base_lm.MAX_HISTORY_SIZE = calls

    del base_lm.GLOBAL_HISTORY[: max(0, len(base_lm.GLOBAL_HISTORY) - calls)]


def failure(error: BaseException) -> Failure:
    """Describe an exception: its class and bases, its scrubbed message, and DSPy's retryable verdict."""
    return Failure(
        ancestry=[cls.__name__ for cls in type(error).__mro__[:-1]],
        message=scrub(str(error)),
        retryable=isinstance(error, Exception) and dspy.is_retryable_lm_error(error),
    )


def broken(mismatch: Mismatch) -> Failure:
    """Describe a reply that breaks the definition, named for the Mismatch: where, and how; never retryable."""
    return Failure(ancestry=[type(mismatch).__name__], message=scrub(str(mismatch)), retryable=False)


def stop(error: BaseException) -> Stop:
    """Describe a host's stop: its class, and its public attributes JSON can carry, for Ruby to map."""
    attributes: dict[str, JsonValue] = {}

    for name, value in vars(error).items():
        if not name.startswith("_") and isinstance(value, str | int | float | bool | None):
            attributes[name] = scrub(value) if isinstance(value, str) else value

    return Stop(python_class=type(error).__name__, attributes=attributes)


def scrub(text: str) -> str:
    """`text`'s first line, cut where a header or key may start, key-like words redacted, and kept short."""
    line = _utf8(text).split("\n", 1)[0]
    cut = SECRET_START.search(line)

    if cut is not None:
        line = line[: cut.start()] + "[cut]"

    return KEYS.sub("[redacted]", line)[:MESSAGE_LIMIT]


def _leaf() -> dspy.Predict | None:
    # The innermost Predict on the call path makes the model call; a ChainOfThought holds one, and a direct call none.
    modules = reversed(dspy.settings.caller_modules or [])

    return next((module for module in modules if isinstance(module, dspy.Predict)), None)


def _entry(history: list[dict[str, object]], outputs: object) -> _Entry | None:
    # A call returns its entry's response for a Request, and its outputs for a prompt string.
    entries = cast("list[_Entry]", history)

    return next(
        (entry for entry in reversed(entries) if outputs is entry["response"] or outputs is entry["outputs"]),
        None,
    )


def _messages(request: Request) -> list[Message]:
    records = cast("list[_Record]", history_messages(request))

    return [Message(role=record["role"], text=_text(record["content"])) for record in records]


def _reply(outputs: list[str | _Output]) -> list[Message]:
    # A call of several candidates is one call with an output for each (clients/execution.py:497-507).
    return [_assistant(output) for output in outputs]


def _assistant(output: str | _Output) -> Message:
    if isinstance(output, str):
        return Message(role="assistant", text=_utf8(output))

    thinking = output.get("reasoning_content")

    return Message(
        role="assistant",
        text=_utf8(output.get("text") or ""),
        thinking=None if thinking is None else _utf8(thinking),
    )


def _text(content: str | list[_Part]) -> str:
    return _utf8(content if isinstance(content, str) else "".join(part.get("text", "") for part in content))


def _usage(usage: _Usage) -> Usage | None:
    if "prompt_tokens" not in usage or "completion_tokens" not in usage:
        return None

    prompt = usage.get("prompt_tokens_details") or _Details()
    completion = usage.get("completion_tokens_details") or _Details()

    return Usage(
        prompt_tokens=usage["prompt_tokens"],
        completion_tokens=usage["completion_tokens"],
        cached_tokens=prompt.get("cached_tokens", 0),
        cache_creation_tokens=prompt.get("cache_creation_tokens", 0),
        reasoning_tokens=completion.get("reasoning_tokens", 0),
    )


def _settings(request: Request | None) -> Settings:
    if request is None:
        return Settings()

    config = request.config
    reasoning = config.reasoning

    return Settings(
        temperature=config.temperature,
        max_tokens=config.max_tokens,
        reasoning_effort=None if reasoning is None else reasoning.effort,
        thinking_budget=None if reasoning is None else reasoning.thinking_budget,
    )


def _cache_hit(entry: _Entry) -> bool:
    response = entry["response"]
    first = response[0] if isinstance(response, tuple) else response

    return not entry["usage"] and bool(usage_dict(first))


def _utf8(text: str) -> str:
    # A lone surrogate cannot be written as UTF-8, and one would spoil the whole reply line.
    return text.encode("utf-8", "replace").decode("utf-8")
