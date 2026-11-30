"""What DSPy tells Ruby, read from DSPy's own objects as each model call goes out and ends.

The DSPy 3.5.0 and LiteLLM 1.111.0 internals read here, to check at each bump (stubtest covers python/typings/):
- caller_modules' innermost Predict (primitives/module.py:92-101), the same as a call is sent as when it starts, none
  for a direct call;
- a sent call's PreparedCall and the CallResult it gives (clients/execution.py:40-48, clients/call_result.py:90-122),
  the values DSPy writes its own history entry from (clients/execution.py:549-573), a cached result's usage empty and
  its cost the call's it repeats (:118-122), and the costs' details (clients/costs.py);
- request.config and history_messages (_vendor/lm15/types.py:2000-2040, clients/lm15_boundary.py:160-170);
- toDict, Reasoning, Example's base, items and input keys, and a Predict's demos, read in conversion.py and build.py
  (primitives/example.py:91-126, 198-210, 252, 330-358, adapters/types/reasoning.py:10-17, predict/predict.py:156);
- Tool's reading of a function (adapters/types/tool.py:148-190), and its parsing of the model's arguments before the
  call (:192-223, 284-286), read in standins.py;
- ReAct's one Predict at `react`, its writing of the signature's text into its own, its tools table, its History, its
  termination reasons and the error text it shows the model (predict/react.py:52-137, 176, 245-251), read in build.py;
- DummyLM's answers: a list kept as `self.answers`, an iterator each call takes `next(answers, {"answer": "No more
  responses"})` of, and a dict's first key the last message holds (utils/dummies.py:69-89, clients/engines/
  dummy_engine.py:25-38), read in build.py and standins.py; and what its scripted answers meet, which the specs run:
  ChainOfThought's `plan` fallback (predict/chain_of_thought.py:46-53), ReAct's next_thought and tool_calls
  (predict/react.py:121-122), the implicit XMLAdapter (adapters/utils.py:24-29) and ChatAdapter's JSON fallback
  (adapters/chat_adapter.py:86-94);
- the adapters' native tool calls (adapters/base.py:113-158, 178-240; json_adapter.py:47; utils.py:29) and the
  Responses choice (clients/backend_selection.py:76), which the tests' stand-in provider answers;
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
- the history's bounds, trimmed by an unlocked check and pop (clients/base_lm.py:12-31), read in serve.py;
- named_predictors (primitives/base_module.py:24-64), mirrored in Ruby's DSPyRb::Module;
- the exception tree and is_retryable_lm_error (utils/exceptions.py:9-302), mirrored in lib/dspy_rb/errors.rb.
"""

import logging
import os
import re
import threading
import time
from collections.abc import Generator
from contextlib import contextmanager
from dataclasses import dataclass, field
from typing import Final, TypedDict, cast

import dspy
from dspy.clients.call_result import CallResult
from dspy.clients.execution import PreparedCall
from dspy.clients.lm15_boundary import history_messages
from dspy.lm15 import Request

from dspy_rb.server import traffic
from dspy_rb.server.pulse import Pulse
from dspy_rb.server.slots import Slots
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


class _Part(TypedDict, total=False):
    text: str


class _Record(TypedDict):
    role: str
    content: str | list[_Part]


@dataclass(frozen=True)
class Sent:
    """A model call as it went out: the Predict that made it, None for a direct call, and when."""

    leaf: dspy.Predict | None
    at: float


@dataclass
class Recorder:
    """One request's model calls: each counted as it goes out, and written to Ruby as it ends, else counted."""

    channel: Channel
    exchange: Exchange

    # Watches its calls while they run, so Python writes Ruby the alive line while Ruby waits for their progress.
    pulse: Pulse | None = None

    # In attach mode, the host's slots its calls hold.
    slots: Slots | None = None

    # The process it was made in, whose calls alone it records.
    pid: int = field(init=False, default_factory=os.getpid)
    _running: int = field(init=False, default=0)
    _unrecorded: int = field(init=False, default=0)

    # Set as the reply is written: from then on, each call that ends is one Ruby follows, so it writes a line.
    _replied: bool = field(init=False, default=False)

    # Held while a call is counted or written and while the reply is: each call is before the reply, or counted running
    # in it.
    _lock: threading.Lock = field(init=False, default_factory=threading.Lock)

    @contextmanager
    def settled(self) -> Generator[tuple[int, int]]:
        """Hold still, for the reply, the counts of the calls not recorded and of those still running."""
        with self._lock:
            self._replied = True

            yield self._unrecorded, self._running

    def running(self) -> int:
        """Count the calls still running, as the pulse asks at each beat."""
        with self._lock:
            return self._running

    def sent(self) -> Sent | None:
        """Count a call as it goes out, raising Halted once its request has stopped; what it knows, else None."""
        start = _start()

        # Under the reply's lock, after the reply marks its request answered: a call is counted running exactly when it
        # can still go out.
        with self._lock:
            if self.exchange.stopped():
                raise traffic.Halted

            self._running += 1

        if self.pulse is not None:
            self.pulse.watch(self)

        return start

    def ended(
        self,
        start: Sent | None,
        lm: dspy.BaseLM,
        call: PreparedCall,
        outcome: CallResult | BaseException,
    ) -> None:
        """Write a call to Ruby as it ended: what came back and what it cost, or how it failed; else count it."""
        line = None if start is None else self._line(start, lm, call, outcome)

        with self._lock:
            self._running -= 1

            if line is not None:
                self.channel.write(line)
            elif self._replied:
                self.channel.write(lines.line_or_raise(Progress(id=self.exchange.request)))
            else:
                self._unrecorded += 1

    def _line(
        self,
        start: Sent,
        lm: dspy.BaseLM,
        call: PreparedCall,
        outcome: CallResult | BaseException,
    ) -> str | None:
        try:
            line = lines.line(Progress(id=self.exchange.request, call=self._call(start, lm, call, outcome)))
        except Exception:
            LOGGER.exception("dspy-rb could not read a model call's facts; the reply counts it unrecorded")
            return None

        if isinstance(line, Mismatch):
            LOGGER.error("dspy-rb could not record a model call (%s); the reply counts it unrecorded", line)
            return None

        return line

    def _call(self, start: Sent, lm: dspy.BaseLM, call: PreparedCall, outcome: CallResult | BaseException) -> Call:
        sent = _messages(call.request)
        result = None if isinstance(outcome, BaseException) else outcome

        return Call(
            component=self.exchange.component_of(start.leaf),
            instruction=None if start.leaf is None else instruction(start.leaf),
            model=lm.model,
            response_model=None if result is None else result.response_model,
            messages=sent if result is None else [*sent, *_reply(cast("list[str | _Output]", result.outputs))],
            usage=None if result is None else _usage(cast("_Usage", result.usage)),
            settings=_settings(call.request),
            cache_hit=result is not None and result.cache_hit,
            duration_ms=round((time.monotonic() - start.at) * 1000),
            outcome="completed" if result is not None else "failed",
            error=failure(outcome) if isinstance(outcome, BaseException) else None,
            cost=None if result is None else result.cost,
            cost_details=None if result is None else cast("dict[str, JsonValue]", result.cost_details) or None,
        )


def instruction(leaf: dspy.Predict) -> str:
    """Read the raw text `leaf` holds, which DSPy sets to its default when none was given."""
    return cast("str", leaf.signature.__doc__)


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


def _start() -> Sent | None:
    # Read inside DSPy's call, which a fault here would fail: the call is counted unrecorded instead.
    try:
        return Sent(leaf=_leaf(), at=time.monotonic())
    except Exception:
        LOGGER.exception("dspy-rb could not read a model call's start; the reply counts it unrecorded")
        return None


def _leaf() -> dspy.Predict | None:
    # The innermost Predict on the call path makes the model call; a ChainOfThought holds one, and a direct call none.
    modules = reversed(dspy.settings.caller_modules or [])

    return next((module for module in modules if isinstance(module, dspy.Predict)), None)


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


def _settings(request: Request) -> Settings:
    config = request.config
    reasoning = config.reasoning

    return Settings(
        temperature=config.temperature,
        max_tokens=config.max_tokens,
        reasoning_effort=None if reasoning is None else reasoning.effort,
        thinking_budget=None if reasoning is None else reasoning.thinking_budget,
    )


def _utf8(text: str) -> str:
    # A lone surrogate cannot be written as UTF-8, and one would spoil the whole reply line.
    return text.encode("utf-8", "replace").decode("utf-8")
