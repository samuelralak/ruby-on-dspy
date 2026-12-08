"""The wire's one reader and writer of lines, against the generated definition."""

import dataclasses
import json
import re

import pytest

from dspy_rb.values import Malformed, Mismatch
from dspy_rb.wire import lines
from dspy_rb.wire.lines import DEFINITION, MismatchError
from dspy_rb.wire.shapes import (
    LM,
    VIEWS,
    Call,
    CallRequest,
    Cancel,
    Cancelled,
    Completed,
    DummyLM,
    Generate,
    Hello,
    JsonValue,
    Progress,
    Raised,
    Returned,
    RubyFailure,
    Settings,
)

UNNAMED: dict[str, JsonValue] = {"kind": "predict", "fields": [{"name": "", "role": "input"}]}
BARE: dict[str, JsonValue] = {"kind": "predict", "fields": []}

# A declared type bound to any name but the gem's own form.
NAMED_ANY: dict[str, JsonValue] = {
    "name": "u",
    "role": "output",
    "type": "dspy",
    "custom_types": {"dspy": {"kind": "Noul", "options": []}},
}

# A key travels in no request, so the reader refuses one before anything is built.
KEYED: dict[str, JsonValue] = {"model": "openai/m", "options": {"api_key": "a secret"}}


def test_the_generated_table_has_a_view_for_every_shape_with_its_keys() -> None:
    assert set(VIEWS) == set(DEFINITION["shapes"])

    for name, view in VIEWS.items():
        assert [key.name for key in dataclasses.fields(view)] == list(DEFINITION["shapes"][name]), name


def test_read_gives_each_request_as_its_typed_view() -> None:
    line = json.dumps(
        {
            "id": 3,
            "kind": "call",
            "program": {
                "kind": "predict",
                "fields": [
                    {"name": "q", "role": "input"},
                    {"name": "a", "role": "output"},
                ],
            },
            "lm": {"model": "openai/m", "options": {}},
            "inputs": {"q": ["one", None]},
        },
    )

    request = lines.read(line.encode())

    assert isinstance(request, CallRequest)
    assert request.lm == LM(model="openai/m", options={})
    assert request.inputs == {"q": ["one", None]}
    assert (request.component, request.adapter) == (None, None)
    assert lines.read(b'{"id": 1, "kind": "hello", "protocol": 1}') == Hello(id=1, protocol=1)


@pytest.mark.parametrize(
    ("line", "request_id", "reason"),
    [
        (b"[1, 2]", None, "the line: no kind the wire has"),
        (b'{"id": 2, "kind": "describe", "predictor": {"kind": "predict", "fields": "x"}}', 2, "fields: not an array"),
        (b'{"id": 3, "kind": "hello", "protocol": true}', 3, "protocol: not integer"),
        (b'{"id": 4, "kind": "call", "program": {"kind": "guess", "fields": []}}', 4, "program.kind: not one of"),
        (b'{"id": 0, "kind": "hello"}', None, "id: less than 1"),
        (b'{"id": true, "kind": "hello"}', None, "id: not integer"),
        (b'{"id": 5, "kind": "hello", "protocol": "\xff"}', None, "not JSON"),
        (b'{"id": 6, "kind": "hello", "protocol": 1, "protocol": 2}', None, "a key is repeated"),
        (b'{"id": 7, "kind": "hello", "protocol": NaN}', None, "not JSON"),
        (
            json.dumps({"id": 8, "kind": "describe", "predictor": UNNAMED}),
            8,
            "predictor.fields[0].name: not of the form",
        ),
        (
            json.dumps({"id": 9, "kind": "call", "program": BARE, "lm": {"model": "", "options": {}}, "inputs": {}}),
            9,
            "lm.model: shorter than 1",
        ),
        (
            json.dumps({"id": 10, "kind": "call", "program": BARE, "lm": KEYED, "inputs": {}}),
            10,
            "lm.options: holds api_key",
        ),
        (
            json.dumps(
                {"id": 11, "kind": "generate", "lm": {"answers": {"crashes": "bug"}}, "prompt": "", "options": {}},
            ),
            11,
            "lm.answers.crashes: not values",
        ),
        (
            json.dumps({"id": 12, "kind": "describe", "predictor": {"kind": "predict", "fields": [NAMED_ANY]}}),
            12,
            "predictor.fields[0].custom_types.dspy: not of the form Decision_[0-9a-f]{64}",
        ),
    ],
)
def test_read_refuses_a_line_saying_where_and_why_under_its_id(
    line: bytes | str,
    request_id: int | None,
    reason: str,
) -> None:
    refused = lines.read(line)

    assert isinstance(refused, Malformed)
    assert refused.reply.id == request_id
    assert reason in refused.reply.reason


@pytest.mark.parametrize(
    ("predictor", "where"),
    [
        ({"kind": "predict", "fields": [{"name": "answer: os", "role": "output"}]}, "fields[0]"),
        ({"kind": "predict", "fields": [{"name": "\uff41nswer", "role": "output"}]}, "fields[0]"),
        (
            {"kind": "react", "fields": [], "tools": [{"name": "t", "args": [{"name": "1key", "required": True}]}]},
            "tools[0].args[0]",
        ),
    ],
)
def test_read_refuses_a_field_or_argument_whose_name_is_no_identifier(predictor: JsonValue, where: str) -> None:
    refused = lines.read(json.dumps({"id": 1, "kind": "describe", "predictor": predictor}))

    assert isinstance(refused, Malformed)
    assert f"predictor.{where}.name: not of the form" in refused.reply.reason


def test_a_dummy_lms_answers_read_as_a_list_or_by_text_each_its_values() -> None:
    line: dict[str, JsonValue] = {"id": 4, "kind": "generate", "prompt": "Hi", "options": {}}
    listed = lines.read(json.dumps({**line, "lm": {"answers": [{"category": "bug"}], "reasoning": True}}))
    keyed = lines.read(json.dumps({**line, "lm": {"answers": {"crashes": {"category": "bug"}}}}))

    assert isinstance(listed, Generate)
    assert isinstance(keyed, Generate)
    assert listed.lm == DummyLM(answers=[{"category": "bug"}], reasoning=True)
    assert keyed.lm == DummyLM(answers={"crashes": {"category": "bug"}})


def test_a_call_with_an_lm_of_neither_form_is_refused() -> None:
    line = json.dumps(
        {
            "id": 5,
            "kind": "call",
            "program": {"kind": "predict", "fields": []},
            "lm": {"model": "m"},
            "inputs": {},
        },
    )

    refused = lines.read(line)

    assert isinstance(refused, Malformed)
    assert "lm: matches none of its forms" in refused.reply.reason


def test_a_reply_is_read_back_through_the_same_definition() -> None:
    reply = Completed(id=1, outputs={"answer": "Paris"}, running=2)

    assert lines.read(lines.line_or_raise(reply), "from_python") == reply


def test_dump_leaves_absent_keys_out_and_keeps_nulls_inside_values() -> None:
    reply = Completed(id=1, outputs={"answer": None, "nested": {"k": None}})

    assert lines.dump(reply) == {
        "id": 1,
        "kind": "completed",
        "outputs": {"answer": None, "nested": {"k": None}},
        "unrecorded": 0,
        "running": 0,
    }
    assert lines.dump(LM(model="m", options={})) == {"model": "m", "options": {}}


def made(*, response_model: str | None = None, duration_ms: int = 1) -> Call:
    """Make a model call's facts, with the response model and duration given."""
    return Call(
        id="c1",
        instruction="x",
        model="m",
        response_model=response_model,
        messages=[],
        settings=Settings(),
        cache_hit=False,
        duration_ms=duration_ms,
        outcome="completed",
    )


@pytest.mark.parametrize(
    ("call", "where"),
    [
        (made(response_model=""), "call.response_model: shorter than 1"),
        (made(duration_ms=-5), "call.duration_ms: less than 0"),
    ],
)
def test_a_line_ruby_would_refuse_is_never_written(call: Call, where: str) -> None:
    progress = Progress(id=7, call=call)
    written = lines.line(progress)

    assert isinstance(written, Mismatch)
    assert str(written) == where

    broken = lines.read(json.dumps(lines.dump(progress)), "from_python")

    assert isinstance(broken, Malformed)
    assert re.search(r"less than|shorter than", broken.reply.reason)


def test_a_reply_line_refuses_a_value_json_cannot_carry() -> None:
    written = lines.line(Completed(id=1, outputs={"x": float("nan")}))

    assert isinstance(written, Mismatch)
    assert "holds what JSON cannot carry (Out of range float" in str(written)


def test_a_line_that_breaks_only_by_a_fault_here_raises() -> None:
    with pytest.raises(MismatchError, match=re.escape("call.duration_ms: less than 0")):
        lines.line_or_raise(Progress(id=7, call=made(duration_ms=-5)))

    assert lines.line_or_raise(Cancelled(id=7)) == '{"id": 7, "kind": "cancelled", "unrecorded": 0, "running": 0}'


def test_rubys_own_lines_read_as_their_views_any_json_value_among_them() -> None:
    returned = b'{"id": 1, "kind": "returned", "value": [1, {"a": null}]}'
    raised = b'{"id": 2, "kind": "raised", "error": {"ruby_class": "E", "message": "m", "fatal": false, "of": 7}}'

    assert lines.read(returned) == Returned(id=1, value=[1, {"a": None}])
    assert lines.read(raised) == Raised(id=2, error=RubyFailure(ruby_class="E", message="m", fatal=False, of=7))
    assert lines.read(b'{"kind": "cancel", "of": 3}') == Cancel(of=3)


def test_a_broken_answer_says_its_kind_so_its_id_is_never_taken_for_a_requests() -> None:
    broken = lines.read(b'{"id": 4, "kind": "returned", "note": 1}')

    assert isinstance(broken, Malformed)
    assert (broken.kind, broken.reply.id) == ("returned", 4)
