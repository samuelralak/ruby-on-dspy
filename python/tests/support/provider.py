"""A stand-in for OpenAI, Anthropic, Gemini and TypeSafe on 127.0.0.1, answering by script, native tool calls too."""

import json
import re
import socket
import sys
import threading
import time
from collections.abc import Iterator
from dataclasses import dataclass, field
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Final, cast, override

type Json = str | int | float | bool | None | list[Json] | dict[str, Json]

# Every DSPy adapter lists the output fields so in its system message.
OUTPUTS: Final = re.compile(r"Your output fields are:\n(.*?)(?:\n\n|\Z)", re.DOTALL)
FIELD: Final = re.compile(r"^\d+\. `(\w+)`", re.MULTILINE)
USAGE: Final = (40, 8, 0, 0)
OK: Final = 200

# Characters in each piece of a streamed reply's text.
PIECE: Final = 6
RULE_KEYS: Final = frozenset(
    {"match", "fields", "text", "status", "delay", "tool_calls", "retry_after", "once", "usage", "pause", "cut"},
)


class ScriptError(ValueError):
    """A script rule the provider cannot follow."""


@dataclass(frozen=True, kw_only=True)
class ToolCall:
    """A tool call a reply makes natively, by the tool's name and its arguments, with an id of its own."""

    id: str
    name: str
    args: dict[str, Json]


@dataclass(frozen=True, kw_only=True)
class Rule:
    """One scripted answer: the text a request must hold, then the reply's fields or text, tool calls, status, delay."""

    match: str = ""
    fields: dict[str, Json] = field(default_factory=dict[str, Json])
    text: str | None = None
    tool_calls: tuple[ToolCall, ...] = ()
    status: int = OK
    delay: float = 0.0

    # A failure's Retry-After header, in seconds, which DSPy's retry waits out (clients/execution.py:273-275, 507).
    retry_after: int | None = None

    # Answers one request, then gives way to the rules after it.
    once: bool = False

    # The prompt and completion tokens the reply reports, then Anthropic's cache reads and writes, in place of USAGE.
    usage: tuple[int, int, int, int] = USAGE

    # Seconds before each piece of a streamed reply.
    pause: float = 0.0

    # Pieces of a streamed reply written before an error ends it, as a provider failing mid-answer does; 0, none.
    cut: int = 0

    @classmethod
    def of(cls, data: dict[str, Json], place: int = 0) -> "Rule":
        """Make the rule `data` gives, at `place` in its script; an unknown key or a wrong type is refused."""
        unknown = sorted(set(data) - RULE_KEYS)

        if unknown:
            message = f"a rule has no key {unknown[0]}"

            raise ScriptError(message)

        fields = data.get("fields", {})
        text = data.get("text")
        delay = data.get("delay", 0.0)

        if not isinstance(fields, dict):
            message = "a rule's fields are an object"

            raise ScriptError(message)

        if text is not None and not isinstance(text, str):
            message = "a rule's text is a string"

            raise ScriptError(message)

        if isinstance(delay, bool) or not isinstance(delay, int | float):
            message = "a rule's delay is a number of seconds"

            raise ScriptError(message)

        retry_after = data.get("retry_after")

        if retry_after is not None and (isinstance(retry_after, bool) or not isinstance(retry_after, int)):
            message = "a rule's retry_after is a whole number of seconds"

            raise ScriptError(message)

        return cls(
            match=_typed(data, "match", str, ""),
            fields=fields,
            text=text,
            tool_calls=_tool_calls(data.get("tool_calls", []), place),
            status=_typed(data, "status", int, OK),
            delay=float(delay),
            retry_after=retry_after,
            once=_typed(data, "once", bool, False),  # noqa: FBT003 - the default, by its place in the call.
            usage=_usage(data.get("usage", list(USAGE))),
            pause=_typed(data, "pause", float, 0.0),
            cut=_typed(data, "cut", int, 0),
        )


@dataclass(kw_only=True)
class Script:
    """The rules in force, and every request seen since the last reset."""

    rules: list[Rule] = field(default_factory=list[Rule])
    recorded: list[Json] = field(default_factory=list[Json])
    lock: threading.Lock = field(default_factory=threading.Lock)

    def reply(self, path: str, raw: str, headers: dict[str, Json]) -> tuple[int, Json, dict[str, str], Rule]:
        """Record the request, then answer it as the first matching rule says: the reply, its headers, and the rule."""
        with self.lock:
            self.recorded.append({"path": path, "body": raw, "headers": headers})
            rule = next((rule for rule in self.rules if rule.match in raw), Rule())

            if rule.once:
                self.rules.remove(rule)

        time.sleep(rule.delay)

        if rule.status != OK:
            failure: Json = {"error": {"message": "scripted failure", "type": "scripted", "code": rule.status}}
            added = {} if rule.retry_after is None else {"Retry-After": str(rule.retry_after)}

            return rule.status, failure, added, rule

        body = cast("dict[str, Json]", json.loads(raw))

        if path.endswith("/systemone"):
            return OK, _decided(body, rule.fields, rule.usage), {}, rule

        text = rule.text if rule.text is not None else _rendered(body, rule.fields)

        return OK, _shaped(path, body, text, rule.tool_calls, rule.usage), {}, rule


def _strings(value: Json) -> list[str]:
    if isinstance(value, str):
        return [value]

    if isinstance(value, list):
        return [text for item in value for text in _strings(item)]

    if isinstance(value, dict):
        return [text for item in value.values() for text in _strings(item)]

    return []


def _rendered(body: dict[str, Json], values: dict[str, Json]) -> str:
    text = "\n".join(_strings(body))
    listed = OUTPUTS.search(text)
    names = FIELD.findall(listed.group(1)) if listed else []
    answers = {name: values.get(name, "x") for name in names}

    shown = {name: value if isinstance(value, str) else json.dumps(value) for name, value in answers.items()}

    # First, since ReAct's chat prompt holds "JSON object" too, in its note on the tool calls' format.
    if "[[ ## completed ## ]]" in text:
        return "".join(f"[[ ## {name} ## ]]\n{value}\n\n" for name, value in shown.items()) + "[[ ## completed ## ]]"

    if "JSON object" in text:
        return json.dumps(answers)

    return "\n".join(f"<{name}>\n{value}\n</{name}>" for name, value in shown.items())


def _decided(body: dict[str, Json], values: dict[str, Json], usage: tuple[int, int, int, int]) -> Json:
    # As TypeSafe's System One answers: each question by the rule's evidence for it, typed as asked.
    questions = cast("dict[str, dict[str, Json]]", body["questions"])
    answers: dict[str, Json] = {
        name: {"type": asked["type"], **cast("dict[str, Json]", values.get(name, {}))}
        for name, asked in questions.items()
    }

    return {"model": body["model"], "answers": answers, "usage": {"input_tokens": usage[0], "output_tokens": usage[1]}}


def _shaped(
    path: str,
    body: dict[str, Json],
    text: str,
    calls: tuple[ToolCall, ...],
    usage: tuple[int, int, int, int],
) -> Json:
    model = body.get("model", "standin")
    sent, said, read, written = usage

    if path.endswith("/chat/completions"):
        message: dict[str, Json] = {"role": "assistant", "content": text}

        if calls:
            message["tool_calls"] = [
                {"id": call.id, "type": "function", "function": {"name": call.name, "arguments": json.dumps(call.args)}}
                for call in calls
            ]

        choice: Json = {"index": 0, "message": message, "finish_reason": "tool_calls" if calls else "stop"}

        return {
            "id": "chatcmpl-standin",
            "object": "chat.completion",
            "created": 0,
            "model": model,
            "choices": [choice],
            "usage": {"prompt_tokens": sent, "completion_tokens": said, "total_tokens": sent + said},
        }

    if path.endswith("/responses"):
        content: list[Json] = [{"type": "output_text", "text": text, "annotations": []}]
        output: list[Json] = [
            {"type": "message", "id": "msg", "status": "completed", "role": "assistant", "content": content},
        ]

        output.extend(
            {
                "type": "function_call",
                "id": f"fc_{call.id}",
                "call_id": call.id,
                "name": call.name,
                "arguments": json.dumps(call.args),
                "status": "completed",
            }
            for call in calls
        )

        return {
            "id": "resp-standin",
            "object": "response",
            "created_at": 0,
            "status": "completed",
            "model": model,
            "output": output,
            "usage": {"input_tokens": sent, "output_tokens": said, "total_tokens": sent + said},
        }

    if path.endswith("/messages"):
        blocks: list[Json] = [{"type": "text", "text": text}]

        blocks.extend({"type": "tool_use", "id": call.id, "name": call.name, "input": call.args} for call in calls)

        return {
            "id": "msg-standin",
            "type": "message",
            "role": "assistant",
            "model": model,
            "content": blocks,
            "stop_reason": "tool_use" if calls else "end_turn",
            # Real replies' cache counts, which lm15 needs to know the input (_vendor/lm15/providers/anthropic.py:141).
            "usage": {
                "input_tokens": sent,
                "output_tokens": said,
                "cache_read_input_tokens": read,
                "cache_creation_input_tokens": written,
            },
        }

    parts: list[Json] = [{"text": text}]

    parts.extend({"functionCall": {"name": call.name, "args": call.args}} for call in calls)

    return {
        "candidates": [{"content": {"parts": parts, "role": "model"}, "finishReason": "STOP"}],
        "usageMetadata": {"promptTokenCount": sent, "candidatesTokenCount": said, "totalTokenCount": sent + said},
    }


def _handler(script: Script) -> type[BaseHTTPRequestHandler]:
    class Handler(BaseHTTPRequestHandler):
        """Answers the control paths, and every other POST as a provider would."""

        def do_GET(self) -> None:
            """Give every request recorded since the last reset."""
            with script.lock:
                recorded: Json = list(script.recorded)

            self.answer(OK, {"requests": recorded})

        def do_POST(self) -> None:
            """Replace the script, reset it, or answer a provider's request."""
            raw = self.rfile.read(int(self.headers.get("Content-Length", "0"))).decode()

            if self.path == "/__script":
                rules = cast("dict[str, list[dict[str, Json]]]", json.loads(raw))["rules"]
                parsed = [Rule.of(rule, place) for place, rule in enumerate(rules)]

                with script.lock:
                    script.rules = parsed

                self.answer(OK, {})
            elif self.path == "/__reset":
                with script.lock:
                    script.rules, script.recorded = [], []

                self.answer(OK, {})
            else:
                # Every header, by its name in lower case, as HTTP compares names.
                headers: dict[str, Json] = {name.lower(): value for name, value in self.headers.items()}

                status, body, added, rule = script.reply(self.path, raw, headers)

                if status == OK and self.path.endswith("/chat/completions") and json.loads(raw).get("stream"):
                    self.stream(cast("dict[str, Json]", body), rule)
                else:
                    self.answer(status, body, added)

        def answer(self, status: int, body: Json, added: dict[str, str] | None = None) -> None:
            """Write `body` as the JSON reply with `status`, and any headers `added`."""
            data = json.dumps(body).encode()

            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))

            for name, value in (added or {}).items():
                self.send_header(name, value)

            self.end_headers()
            self.wfile.write(data)

        def stream(self, body: dict[str, Json], rule: Rule) -> None:
            """Write a chat completion as OpenAI streams it, a frame at a time."""
            self.send_response(OK)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            self.wfile.writelines(_frames(body, rule))

        def log_request(self, code: int | str = "-", size: int | str = "-") -> None:
            """Log no line per request: the recorded requests say what came."""

    return Handler


class Server(ThreadingHTTPServer):
    """The provider's server, with room for a burst of calls at once."""

    daemon_threads = True

    # The default backlog of 5 lets a burst of calls be reset.
    request_queue_size = 128

    @override
    def handle_error(
        self,
        request: socket.socket | tuple[bytes, socket.socket],
        client_address: tuple[str, int],
    ) -> None:
        """Print a fault, but no client that hung up before its reply, as a spec's timeout or a killed Python does."""
        if isinstance(sys.exception(), BrokenPipeError | ConnectionResetError):
            return

        super().handle_error(request, client_address)


def main() -> None:
    """Serve on a free port, after printing it."""
    server = Server(("127.0.0.1", 0), _handler(Script()))

    sys.stdout.write(f"ready {server.server_address[1]}\n")
    sys.stdout.flush()
    server.serve_forever()


# Each call's id is its rule's place and its own, so both runs of a case send the same ids back.
def _tool_calls(data: Json, place: int) -> tuple[ToolCall, ...]:
    if not isinstance(data, list):
        message = "a rule's tool_calls are a list"

        raise ScriptError(message)

    calls: list[ToolCall] = []

    for index, call in enumerate(data):
        if (
            not isinstance(call, dict)
            or not isinstance(call.get("name"), str)
            or not isinstance(call.get("args"), dict)
        ):
            message = "a tool call is an object with a name and an object of args"

            raise ScriptError(message)

        calls.append(
            ToolCall(id=f"call_{place}_{index}", name=str(call["name"]), args=cast("dict[str, Json]", call["args"])),
        )

    return tuple(calls)


def _usage(value: Json) -> tuple[int, int, int, int]:
    match value:
        case [int(), int()] | [int(), int(), int(), int()] if not any(isinstance(each, bool) for each in value):
            return cast("tuple[int, int, int, int]", (*value, 0, 0)[:4])
        case _:
            message = "a rule's usage is its prompt and completion tokens, then any cache reads and writes"

            raise ScriptError(message)


def _frames(body: dict[str, Json], rule: Rule) -> Iterator[bytes]:
    # Its text in pieces and its tool calls, then its end, or an error where the rule cuts it, each after the pause.
    choice = cast("list[dict[str, Json]]", body["choices"])[0]
    message = cast("dict[str, Json]", choice["message"])
    text = cast("str", message["content"])
    calls = cast("list[dict[str, Json]]", message.get("tool_calls", []))
    deltas: list[Json] = [{"content": text[at : at + PIECE]} for at in range(0, len(text), PIECE)]

    deltas.extend({"tool_calls": [{"index": at, **call}]} for at, call in enumerate(calls))

    frames: list[Json] = [{"choices": [{"index": 0, "delta": delta}]} for delta in deltas[: rule.cut or None]]
    failure: Json = {"error": {"message": "scripted failure", "code": "server_error"}}
    finish: Json = {"choices": [{"index": 0, "delta": {}, "finish_reason": choice["finish_reason"]}]}
    usage: Json = {"choices": [], "usage": body["usage"]}

    for frame in [*frames, failure] if rule.cut else [*frames, finish, usage]:
        time.sleep(rule.pause)

        yield f"data: {json.dumps(frame)}\n\n".encode()

    yield b"data: [DONE]\n\n"


def _typed[T](data: dict[str, Json], key: str, kind: type[T], default: T) -> T:
    value = data.get(key, default)

    if not isinstance(value, kind) or isinstance(value, bool) != (kind is bool):
        message = f"a rule's {key} is not of type {kind.__name__}"

        raise ScriptError(message)

    return value


if __name__ == "__main__":
    main()
