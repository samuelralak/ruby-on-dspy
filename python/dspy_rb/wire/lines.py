"""The wire's one reader and writer of lines, checked against wire.json."""

import dataclasses
import json
from collections.abc import Callable
from pathlib import Path
from typing import Any, Final, Literal, NoReturn, cast, overload

from dspy_rb.wire.shapes import VIEWS, JsonValue, Refused, Reply, Request

DEFINITION: Final[dict[str, Any]] = json.loads(Path(__file__).with_name("wire.json").read_text(encoding="utf-8"))
PRIMITIVES: Final[dict[str, Callable[[object], bool]]] = {
    "string": lambda value: isinstance(value, str),
    "integer": lambda value: isinstance(value, int) and not isinstance(value, bool),
    "number": lambda value: isinstance(value, int | float) and not isinstance(value, bool),
    "boolean": lambda value: isinstance(value, bool),
    "values": lambda value: isinstance(value, dict),
}

# The constraints wire.json carries from the Ruby structs, each with how a value breaks it.
CONSTRAINTS: Final[dict[str, tuple[Callable[[Any, Any], bool], str]]] = {
    "min_size": (lambda value, size: len(value) >= size, "shorter than {}"),
    "gteq": (lambda value, least: value >= least, "less than {}"),
    "excludes": (lambda value, key: key not in value, "holds {}"),
}


class LineError(Exception):
    """A line that is not one the wire defines; `reply` refuses it, under the line's id when it has one."""

    def __init__(self, reply: Refused) -> None:
        """Hold `reply`, the refusal to write in the line's place."""
        super().__init__(reply.reason)
        self.reply = reply


class RefusedError(Exception):
    """A well-formed request the server will not run; nothing ran."""


@overload
def read(line: bytes | str) -> Request: ...
@overload
def read(line: bytes | str, direction: Literal["reply"]) -> Reply: ...
def read(line: bytes | str, direction: Literal["request", "reply"] = "request") -> Request | Reply:
    """Read the request on `line`, or a reply for the tests, checked against the definition."""
    data = _parse(line)

    try:
        return cast("Request | Reply", _load(DEFINITION[direction], data, ""))
    except MismatchError as mismatch:
        request_id = _id(data) if direction == "request" else None

        raise LineError(Refused(id=request_id, reason=str(mismatch))) from None


def line(reply: Reply) -> str:
    """Write `reply` as one JSON line; a reply the definition refuses, or a value JSON cannot carry, raises."""
    data = dump(reply)

    _load(DEFINITION["reply"], data, "")

    return json.dumps(data, allow_nan=False, ensure_ascii=False)


def dump(view: object) -> JsonValue:
    """Turn a typed view into JSON values, its absent keys left out."""
    if isinstance(view, list):
        return [dump(item) for item in cast("list[object]", view)]

    if dataclasses.is_dataclass(view) and not isinstance(view, type):
        present = ((key.name, getattr(view, key.name)) for key in dataclasses.fields(view))

        return {name: dump(value) for name, value in present if value is not None}

    return cast("JsonValue", view)


class MismatchError(ValueError):
    """Where a value departs from the definition, and how; never the value itself."""

    def __init__(self, path: str, problem: str) -> None:
        """Say where, and how."""
        super().__init__(f"{path or 'the line'}: {problem}")
        self.path = path


def _parse(line: bytes | str) -> JsonValue:
    try:
        return cast("JsonValue", json.loads(line, object_pairs_hook=_distinct, parse_constant=_constant))
    except ValueError as error:
        raise LineError(Refused(reason=f"not JSON with distinct keys: {error}")) from None


def _distinct(pairs: list[tuple[str, object]]) -> dict[str, object]:
    data = dict(pairs)

    if len(data) < len(pairs):
        message = "a key is repeated"

        raise ValueError(message)

    return data


# Python reads NaN and Infinity by default, which Ruby's reader and JSON itself refuse.
def _constant(name: str) -> NoReturn:
    message = f"{name} is not JSON"

    raise ValueError(message)


def _load(descriptor: dict[str, Any], value: JsonValue, path: str) -> object:
    match descriptor:
        case {"type": "tagged", "tag": tag, "shapes": by_tag}:
            return _tagged(tag, by_tag, value, path)
        case {"type": "shape", "name": name}:
            return _view(name, value, path)
        case {"type": "union", "of": forms}:
            return _union(forms, value, path)
        case {"type": "array", "items": items}:
            return _array(items, value, path)
        case {"type": "enum", "values": allowed}:
            if value not in allowed:
                raise MismatchError(path, f"not one of {', '.join(allowed)}")

            return value
        case {"type": primitive}:
            if not PRIMITIVES[primitive](value):
                raise MismatchError(path, f"not {primitive}")

            _constrained(descriptor.get("constraints", {}), value, path)

            return value
        case _:
            message = f"wire.json holds a descriptor this reader does not know: {descriptor}"

            raise ValueError(message)


def _tagged(tag: str, by_tag: dict[str, str], value: JsonValue, path: str) -> object:
    kind = value.get(tag) if isinstance(value, dict) else None

    if not isinstance(kind, str) or kind not in by_tag:
        raise MismatchError(path, f"no {tag} the wire has")

    return _view(by_tag[kind], value, path)


def _array(items: dict[str, Any], value: JsonValue, path: str) -> list[object]:
    if not isinstance(value, list):
        raise MismatchError(path, "not an array")

    return [_load(items, item, f"{path}[{index}]") for index, item in enumerate(value)]


def _union(forms: list[dict[str, Any]], value: JsonValue, path: str) -> object:
    mismatches: list[MismatchError] = []

    for form in forms:
        try:
            return _load(form, value, path)
        except MismatchError as mismatch:
            mismatches.append(mismatch)

    # The form the value went furthest into is the one it meant.
    deepest = max(mismatches, key=lambda mismatch: len(mismatch.path))

    if len(deepest.path) > len(path):
        raise deepest

    raise MismatchError(path, "matches none of its forms")


def _constrained(constraints: dict[str, object], value: JsonValue, path: str) -> None:
    for name, bound in constraints.items():
        holds, problem = CONSTRAINTS[name]

        if not holds(value, bound):
            raise MismatchError(path, problem.format(bound))


def _view(name: str, value: JsonValue, path: str) -> object:
    if not isinstance(value, dict):
        raise MismatchError(path, f"not an object ({name})")

    keys: dict[str, Any] = DEFINITION["shapes"][name]
    unknown = sorted(set(value) - set(keys))

    if unknown:
        raise MismatchError(path, f"{name} has no key {unknown[0]}")

    loaded: dict[str, object] = {}

    for key, rule in keys.items():
        if key in value:
            loaded[key] = _load(rule["value"], value[key], f"{path}.{key}" if path else key)
        elif rule["required"] and "default" not in rule:
            raise MismatchError(path, f"{name} needs {key}")

    return VIEWS[name](**loaded)


def _id(data: JsonValue) -> int | None:
    match data:
        case {"id": int() as request_id} if not isinstance(request_id, bool) and request_id >= 1:
            return request_id
        case _:
            return None
