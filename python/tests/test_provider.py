"""The stand-in provider: DSPy reads the tool calls it makes natively, in each provider's shape, streamed too."""

import json
import socket
import urllib.error
import urllib.request
from socketserver import BaseRequestHandler
from typing import cast

import dspy
import pytest
from dspy.streaming import StreamListener

from tests.support.bounds import WAIT
from tests.support.provider import Server
from tests.support.scripted import recorded, script


class Asked(dspy.Signature):
    """Use the tools."""

    question: str = dspy.InputField()
    tools: list[dspy.Tool] = dspy.InputField()
    thought: str = dspy.OutputField()
    tool_calls: dspy.ToolCalls = dspy.OutputField()


def weather(city: str) -> str:
    """Give the weather in a city."""
    return city


@pytest.mark.parametrize(
    ("model", "options", "path"),
    [
        ("openai/gpt-4.1-mini", {"api_base": "/v1"}, "/v1/responses"),
        ("openai/gpt-4.1-mini", {"api_base": "/v1", "model_type": "chat"}, "/v1/chat/completions"),
        ("anthropic/claude-haiku-4-5", {"api_base": ""}, "/messages"),
        ("gemini/gemini-2.5-flash", {"api_base": ""}, ":generateContent"),
    ],
)
def test_dspy_reads_the_tool_calls_a_reply_makes_natively(
    provider: str,
    model: str,
    options: dict[str, str],
    path: str,
) -> None:
    rule = {"fields": {"thought": "Look it up."}, "tool_calls": [{"name": "weather", "args": {"city": "Paris"}}]}
    lm = dspy.LM(model, cache=False, num_retries=0, **{**options, "api_base": provider + options["api_base"]})

    script(provider, rule)

    with dspy.context(lm=lm, adapter=dspy.JSONAdapter()):
        predicted = dspy.Predict(Asked)(question="Weather in Paris?", tools=[dspy.Tool(weather)])

    calls = cast("dspy.ToolCalls", predicted.tool_calls).tool_calls

    assert [request["path"].endswith(path) for request in recorded(provider)] == [True]
    assert [(call.name, call.args) for call in calls] == [("weather", {"city": "Paris"})]


def test_dspy_streams_a_chat_completion_written_in_pieces_and_reads_its_native_tool_calls(provider: str) -> None:
    rule = {"fields": {"thought": "Look it up."}, "tool_calls": [{"name": "weather", "args": {"city": "Paris"}}]}
    lm = dspy.LM("openai/gpt-4.1-mini", api_base=f"{provider}/v1", model_type="chat", cache=False, num_retries=0)
    stream = dspy.streamify(dspy.Predict(Asked), stream_listeners=[StreamListener("thought")], async_streaming=False)

    script(provider, rule)

    with dspy.context(lm=lm, adapter=dspy.JSONAdapter()):
        *chunks, predicted = stream(question="Weather in Paris?", tools=[dspy.Tool(weather)])

    calls = cast("dspy.ToolCalls", cast("dspy.Prediction", predicted).tool_calls).tool_calls

    assert (len(chunks) > 1, [(call.name, call.args) for call in calls]) == (True, [("weather", {"city": "Paris"})])


def test_a_rule_once_answers_one_request_and_a_failure_names_its_retry_after(provider: str) -> None:
    script(provider, {"status": 429, "retry_after": 2, "once": True}, {"text": "Paris."})

    url = f"{provider}/v1/chat/completions"
    body = json.dumps({"messages": [{"role": "user", "content": "?"}]}).encode()
    request = urllib.request.Request(url, body, {"Content-Type": "application/json"})  # noqa: S310 - as above.

    with pytest.raises(urllib.error.HTTPError) as refused:
        urllib.request.urlopen(request, timeout=WAIT)  # noqa: S310 - as above.

    with urllib.request.urlopen(request, timeout=WAIT) as answer:  # noqa: S310 - as above.
        text = cast("dict[str, list[dict[str, dict[str, str]]]]", json.load(answer))["choices"][0]["message"]["content"]

    assert (refused.value.code, refused.value.headers["Retry-After"], text) == (429, "2", "Paris.")


def test_a_rule_reports_the_usage_it_names_in_place_of_the_stand_in_s_own(provider: str) -> None:
    script(provider, {"text": "Paris.", "usage": [141, 28]})

    url = f"{provider}/v1/chat/completions"
    body = json.dumps({"messages": [{"role": "user", "content": "?"}]}).encode()
    request = urllib.request.Request(url, body, {"Content-Type": "application/json"})  # noqa: S310 - as above.

    with urllib.request.urlopen(request, timeout=WAIT) as answer:  # noqa: S310 - as above.
        usage = cast("dict[str, dict[str, int]]", json.load(answer))["usage"]

    assert (usage["prompt_tokens"], usage["completion_tokens"]) == (141, 28)


def test_a_client_that_hung_up_before_its_reply_is_no_error_but_any_other_is(
    capsys: pytest.CaptureFixture[str],
) -> None:
    server = Server(("127.0.0.1", 0), BaseRequestHandler)

    try:
        for error in (BrokenPipeError(), ConnectionResetError(), ValueError("a fault in the provider")):
            with socket.socket() as client:
                try:
                    raise error
                except (OSError, ValueError):
                    server.handle_error(client, ("127.0.0.1", 0))
    finally:
        server.server_close()

    printed = capsys.readouterr().err

    assert (printed.count("Exception occurred"), "ValueError: a fault in the provider" in printed) == (1, True)
