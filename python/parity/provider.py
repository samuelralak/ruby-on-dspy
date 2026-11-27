"""A stand-in for the OpenAI, Anthropic and Gemini APIs on 127.0.0.1, answering by script."""

import json
import re
import sys
import threading
import time
from dataclasses import dataclass, field
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Final, cast

type Json = str | int | float | bool | None | list[Json] | dict[str, Json]

# Every DSPy adapter lists the output fields so in its system message.
OUTPUTS: Final = re.compile(r"Your output fields are:\n(.*?)(?:\n\n|\Z)", re.DOTALL)
FIELD: Final = re.compile(r"^\d+\. `(\w+)`", re.MULTILINE)
USAGE: Final = (40, 8)
OK: Final = 200
RULE_KEYS: Final = frozenset({"match", "fields", "text", "status", "delay"})


class ScriptError(ValueError):
    """A script rule the provider cannot follow."""


@dataclass(frozen=True, kw_only=True)
class Rule:
    """One scripted answer: the text a request must hold, then the reply's fields, raw text, status or delay."""

    match: str = ""
    fields: dict[str, Json] = field(default_factory=dict[str, Json])
    text: str | None = None
    status: int = OK
    delay: float = 0.0

    @classmethod
    def of(cls, data: dict[str, Json]) -> "Rule":
        """Make the rule `data` gives; an unknown key or a value of the wrong type is refused, never defaulted."""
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

        return cls(
            match=_typed(data, "match", str, ""),
            fields=fields,
            text=text,
            status=_typed(data, "status", int, OK),
            delay=float(delay),
        )


@dataclass(kw_only=True)
class Script:
    """The rules in force, and every request seen since the last reset."""

    rules: list[Rule] = field(default_factory=list[Rule])
    recorded: list[Json] = field(default_factory=list[Json])
    lock: threading.Lock = field(default_factory=threading.Lock)

    def reply(self, path: str, raw: str, headers: dict[str, Json]) -> tuple[int, Json]:
        """Record the request, then answer it as the first matching rule says."""
        with self.lock:
            self.recorded.append({"path": path, "body": raw, "headers": headers})
            rule = next((rule for rule in self.rules if rule.match in raw), Rule())

        time.sleep(rule.delay)

        if rule.status != OK:
            return rule.status, {"error": {"message": "scripted failure", "type": "scripted", "code": rule.status}}

        body = cast("dict[str, Json]", json.loads(raw))

        return OK, _shaped(path, body, rule.text if rule.text is not None else _rendered(body, rule.fields))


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

    if "JSON object" in text:
        return json.dumps(answers)

    shown = {name: value if isinstance(value, str) else json.dumps(value) for name, value in answers.items()}

    if "[[ ## completed ## ]]" in text:
        return "".join(f"[[ ## {name} ## ]]\n{value}\n\n" for name, value in shown.items()) + "[[ ## completed ## ]]"

    return "\n".join(f"<{name}>\n{value}\n</{name}>" for name, value in shown.items())


def _shaped(path: str, body: dict[str, Json], text: str) -> Json:
    model = body.get("model", "standin")
    sent, said = USAGE

    if path.endswith("/chat/completions"):
        choice: Json = {"index": 0, "message": {"role": "assistant", "content": text}, "finish_reason": "stop"}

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
        output: Json = {"type": "message", "id": "msg", "status": "completed", "role": "assistant", "content": content}

        return {
            "id": "resp-standin",
            "object": "response",
            "created_at": 0,
            "status": "completed",
            "model": model,
            "output": [output],
            "usage": {"input_tokens": sent, "output_tokens": said, "total_tokens": sent + said},
        }

    if path.endswith("/messages"):
        return {
            "id": "msg-standin",
            "type": "message",
            "role": "assistant",
            "model": model,
            "content": [{"type": "text", "text": text}],
            "stop_reason": "end_turn",
            "usage": {"input_tokens": sent, "output_tokens": said},
        }

    return {
        "candidates": [{"content": {"parts": [{"text": text}], "role": "model"}, "finishReason": "STOP"}],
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
                parsed = [Rule.of(rule) for rule in rules]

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

                self.answer(*script.reply(self.path, raw, headers))

        def answer(self, status: int, body: Json) -> None:
            """Write `body` as the JSON reply with `status`."""
            data = json.dumps(body).encode()

            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def log_request(self, code: int | str = "-", size: int | str = "-") -> None:
            """Log no line per request: the recorded requests say what came."""

    return Handler


class Server(ThreadingHTTPServer):
    """The provider's server, with room for a burst of calls at once."""

    daemon_threads = True

    # The default backlog of 5 lets a burst of calls be reset.
    request_queue_size = 128


def main() -> None:
    """Serve on a free port, after printing it."""
    server = Server(("127.0.0.1", 0), _handler(Script()))

    sys.stdout.write(f"ready {server.server_address[1]}\n")
    sys.stdout.flush()
    server.serve_forever()


def _typed[T](data: dict[str, Json], key: str, kind: type[T], default: T) -> T:
    value = data.get(key, default)

    if not isinstance(value, kind) or isinstance(value, bool) != (kind is bool):
        message = f"a rule's {key} is not a {kind.__name__}"

        raise ScriptError(message)

    return value


if __name__ == "__main__":
    main()
