"""The wire's one reader and writer of lines, against the generated definition."""

import dataclasses
import json

import pytest

from dspy_rb.wire import lines
from dspy_rb.wire.lines import DEFINITION, LineError
from dspy_rb.wire.shapes import LM, VIEWS, CallRequest, Completed, Hello, HostLM


def test_the_generated_table_has_a_view_for_every_shape_with_its_keys() -> None:
    """Every shape in the definition has its typed view, with the same keys in the same order."""
    assert set(VIEWS) == set(DEFINITION["shapes"])

    for name, view in VIEWS.items():
        assert [key.name for key in dataclasses.fields(view)] == list(DEFINITION["shapes"][name]), name


def test_read_gives_each_request_as_its_typed_view() -> None:
    """A request line becomes its typed view, nested shapes and free values included."""
    line = json.dumps(
        {
            "id": 3,
            "kind": "call",
            "predictor": {
                "kind": "predict",
                "fields": [
                    {"name": "q", "role": "input"},
                    {"name": "a", "role": "output"},
                ],
            },
            "lm": {"host": "task"},
            "inputs": {"q": ["one", None]},
        },
    )

    request = lines.read(line.encode())

    assert isinstance(request, CallRequest)
    assert request.lm == HostLM(host="task")
    assert request.inputs == {"q": ["one", None]}
    assert (request.component, request.adapter) == (None, None)
    assert lines.read(b'{"id": 1, "kind": "hello", "protocol": 1}') == Hello(id=1, protocol=1)


@pytest.mark.parametrize(
    ("line", "request_id", "reason"),
    [
        (b"[1, 2]", None, "the line: no kind the wire has"),
        (b'{"id": 2, "kind": "describe", "predictor": {"kind": "predict", "fields": "x"}}', 2, "fields: not an array"),
        (b'{"id": 3, "kind": "hello", "protocol": true}', 3, "protocol: not integer"),
        (b'{"id": 4, "kind": "call", "predictor": {"kind": "guess", "fields": []}}', 4, "predictor.kind: not one of"),
        (b'{"id": 0, "kind": "hello"}', None, "Hello needs protocol"),
        (b'{"id": true, "kind": "hello"}', None, "id: not integer"),
        (b'{"id": 5, "kind": "hello", "protocol": "\xff"}', None, "not JSON"),
        (b'{"id": 6, "kind": "hello", "protocol": 1, "protocol": 2}', None, "a key is repeated"),
    ],
)
def test_read_refuses_a_line_saying_where_and_why_under_its_id(
    line: bytes,
    request_id: int | None,
    reason: str,
) -> None:
    """A line that is no request is refused under its id when it has one, saying where and why."""
    with pytest.raises(LineError) as refused:
        lines.read(line)

    assert refused.value.reply.id == request_id
    assert reason in refused.value.reply.reason


def test_a_call_with_an_lm_of_neither_form_is_refused() -> None:
    """An LM that is neither a client's nor a host's is refused."""
    line = json.dumps(
        {
            "id": 5,
            "kind": "call",
            "predictor": {"kind": "predict", "fields": []},
            "lm": {"model": "m"},
            "inputs": {},
        },
    )

    with pytest.raises(LineError, match="lm: matches none of its forms"):
        lines.read(line)


def test_a_reply_is_read_back_through_the_same_definition() -> None:
    """The tests read each reply the server writes through the definition, as Ruby does."""
    reply = Completed(id=1, outputs={"answer": "Paris"}, calls=[])

    assert lines.read(lines.line(reply), "reply") == reply


def test_dump_leaves_absent_keys_out_and_keeps_nulls_inside_values() -> None:
    """Writing a view leaves out its absent keys and keeps a null inside its values."""
    reply = Completed(id=1, outputs={"answer": None, "nested": {"k": None}}, calls=[])

    assert lines.dump(reply) == {
        "id": 1,
        "kind": "completed",
        "outputs": {"answer": None, "nested": {"k": None}},
        "calls": [],
    }
    assert lines.dump(LM(model="m", options={})) == {"model": "m", "options": {}}


def test_a_reply_line_refuses_a_value_json_cannot_carry() -> None:
    """A value JSON cannot carry raises rather than writing a line Ruby would refuse."""
    with pytest.raises(ValueError, match="Out of range float"):
        lines.line(Completed(id=1, outputs={"x": float("nan")}, calls=[]))
