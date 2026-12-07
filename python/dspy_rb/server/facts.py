"""Each model call's facts, read from DSPy's PreparedCall and CallResult, and each error described for Ruby."""

import json
import logging
import os
import re
import threading
import time
import uuid
from collections.abc import Callable, Generator
from contextlib import contextmanager
from dataclasses import dataclass, field
from typing import Final, TypedDict, cast

import dspy
from dspy.clients.call_result import CallResult
from dspy.clients.execution import PreparedCall
from dspy.clients.lm15_boundary import history_messages
from dspy.lm15 import Request

from dspy_rb.server import adaptation, traffic
from dspy_rb.server.pulse import Pulse
from dspy_rb.server.traffic import Exchange
from dspy_rb.values import Mismatch
from dspy_rb.wire import lines
from dspy_rb.wire.channel import Channel
from dspy_rb.wire.shapes import (
    CUT_AT,
    KEY_LIKE,
    Adaptation,
    Call,
    Failure,
    JsonValue,
    Message,
    PendingCall,
    Progress,
    Settings,
    Usage,
)

MESSAGE_LIMIT: Final = 500
LOGGER: Final = logging.getLogger(__name__)

# The parts DSPy's display shows by their data's length, or where they lie (dspy/utils/inspect_history.py:55-60).
MEDIA: Final = ("image", "audio", "video", "document", "binary")

# Records must never hold a key, and a provider's message may echo one: Ruby's rules, carried in the wire's definition.
SECRET_START: Final = re.compile(CUT_AT)
KEYS: Final = re.compile(KEY_LIKE)

# DSPy quotes text it cannot read whole (dspy/adapters/types/image.py:184), which may be base64: shown by length alone.
BASE64: Final = re.compile(r"[A-Za-z0-9+/]{64,}={0,2}")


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


class _Function(TypedDict):
    name: str
    arguments: str


class _ToolCall(TypedDict):
    id: str
    type: str
    function: _Function


class _Output(TypedDict, total=False):
    text: str | None
    reasoning_content: str
    tool_calls: list[_ToolCall]


class _Part(TypedDict, total=False):
    type: str
    text: str
    data: str
    url: str
    file_id: str
    path: str
    media_type: str
    name: str
    input: dict[str, JsonValue]
    content: list["_Part"]
    value: JsonValue


class _Record(TypedDict):
    role: str
    content: str | list[_Part]


@dataclass(frozen=True)
class Sent:
    """A model call as it went out: its id, the Predict that made it, None for a direct call, and when."""

    id: str
    leaf: dspy.Predict | None
    at: float


@dataclass
class Recorder:
    """One request's model calls: each counted as it goes out, and written to Ruby as it ends, else counted."""

    channel: Channel
    exchange: Exchange

    # Watches its calls while they run, so Python writes Ruby the alive line while Ruby waits for their progress.
    pulse: Pulse | None = None

    # Ruby's gates, for a request whose context has them: asked of each call before it goes, raising what refuses it.
    gate: Callable[[PendingCall, dspy.BaseLM], None] | None = None

    # The process it was made in, whose calls alone it records.
    pid: int = field(init=False, default_factory=os.getpid)
    _running: int = field(init=False, default=0)
    _unrecorded: int = field(init=False, default=0)

    # Set as the reply is written: from then on, each call that ends is one Ruby follows, so it writes a line.
    _replied: bool = field(init=False, default=False)

    # Held to count or write a call and to reply: each call is then before the reply, or running in it.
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

    def sent(self, lm: dspy.BaseLM, call: PreparedCall) -> Sent | None:
        """Ask the gates of a call, then count it as it goes out, raising Halted once its request has stopped."""
        made = str(uuid.uuid4())

        # Before the call counts as running: one its gates refuse never goes out.
        if self.gate is not None:
            self.gate(self._pending(made, lm, call), lm)

        start = _start(made)

        # Under the reply's lock: a call is counted running exactly when it can still go out.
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

    def _pending(self, made: str, lm: dspy.BaseLM, call: PreparedCall) -> PendingCall:
        return PendingCall(
            id=made,
            component=self.exchange.component_of(_leaf()),
            model=lm.model,
            messages=_messages(call.request),
            settings=_settings(call.request),
            adaptations=_adaptations(call, None),
            n=call.n,
        )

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
            LOGGER.exception("ruby-on-dspy could not read a model call's facts; the reply counts it unrecorded")
            return None

        if isinstance(line, Mismatch):
            LOGGER.error("ruby-on-dspy could not record a model call (%s); the reply counts it unrecorded", line)
            return None

        return line

    def _call(self, start: Sent, lm: dspy.BaseLM, call: PreparedCall, outcome: CallResult | BaseException) -> Call:
        sent = _messages(call.request)
        result = None if isinstance(outcome, BaseException) else outcome

        return Call(
            id=start.id,
            component=self.exchange.component_of(start.leaf),
            instruction=None if start.leaf is None else instruction(start.leaf),
            model=lm.model,
            response_model=None if result is None else result.response_model,
            messages=sent if result is None else [*sent, *_reply(cast("list[str | _Output]", result.outputs))],
            usage=None if result is None else _usage(cast("_Usage", result.usage)),
            settings=_settings(call.request),
            adaptations=_adaptations(call, result),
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


def scrub(text: str) -> str:
    """`text`'s first line, cut where a header or key may start, key-like words redacted, and kept short."""
    line = _utf8(text).split("\n", 1)[0]
    cut = SECRET_START.search(line)

    if cut is not None:
        line = line[: cut.start()] + "[cut]"

    line = BASE64.sub(lambda run: f"<base64 ({len(run[0])} chars)>", line)

    return KEYS.sub("[redacted]", line)[:MESSAGE_LIMIT]


def _start(made: str) -> Sent | None:
    # Read inside DSPy's call, which a fault here would fail: the call is counted unrecorded instead.
    try:
        return Sent(id=made, leaf=_leaf(), at=time.monotonic())
    except Exception:
        LOGGER.exception("ruby-on-dspy could not read a model call's start; the reply counts it unrecorded")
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

    # Each tool call read as the part DSPy sends it back in (dspy/clients/call_result.py:48-52).
    calls = [
        _Part(type="tool_call", name=call["function"]["name"], input=json.loads(call["function"]["arguments"]))
        for call in output.get("tool_calls", [])
    ]

    return Message(
        role="assistant",
        text=_text([_Part(text=output.get("text") or ""), *calls]),
        thinking=None if thinking is None else _utf8(thinking),
    )


def _text(content: str | list[_Part]) -> str:
    if isinstance(content, str):
        return _utf8(content)

    # A tool's call or result has no text of its own (dspy/_vendor/lm15/serde.py:201-212), so each takes a line.
    text = "".join(_shown(part) for part in content)
    tools = [_tool(part) for part in content if part.get("type") in {"tool_call", "tool_result"}]

    return _utf8("\n".join([text, *tools] if text else tools))


def _shown(part: _Part) -> str:
    # A data part, the state DSPy sends Jev, as DSPy writes one's text in a reply (dspy/clients/call_result.py:37).
    if part.get("type") == "data":
        return json.dumps(part.get("value"), ensure_ascii=False)

    if part.get("type") not in MEDIA:
        return part.get("text", "")

    data = part.get("data")
    where = part.get("url") or part.get("file_id") or part.get("path") or ""
    shown = where if data is None else f"base64 ({len(data)} chars)"

    # As DSPy's display shows it, so no base64 reaches a record.
    return f"<{part.get('type')} {part.get('media_type', '')}: {shown}>"


def _tool(part: _Part) -> str:
    if part.get("type") == "tool_result":
        return _text(part.get("content", []))

    # As DSPy's ToolCalls shows a call, by its name and args alone (dspy/adapters/types/tool.py:398-399).
    return json.dumps({"name": part.get("name"), "args": part.get("input", {})}, ensure_ascii=False)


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


def _adaptations(call: PreparedCall, result: CallResult | None) -> list[Adaptation] | None:
    # A reply holds the gem's changes beside lm15's (calls.py); a call with no reply, the gem's alone.
    found = adaptation.made(call) if result is None else [a for reply in result.responses for a in reply.adaptations]
    made = [
        Adaptation(field=a.field, action=a.action, reason=a.reason, asked=a.asked, applied=a.applied) for a in found
    ]

    # Absent with none, as DSPy's history leaves them out (clients/execution.py:567-569).
    return made or None


def _utf8(text: str) -> str:
    # A lone surrogate cannot be written as UTF-8, and one would spoil the whole reply line.
    return text.encode("utf-8", "replace").decode("utf-8")
