"""The wire's one reader and writer of lines, checked against wire.json."""

import dataclasses
import json
import re
from collections.abc import Callable
from pathlib import Path
from typing import Any, Final, Literal, NoReturn, cast, overload

from dspy_rb.values import Malformed, Mismatch
from dspy_rb.wire.shapes import VIEWS, FromPython, FromRuby, JsonValue, Refused

DEFINITION: Final[dict[str, Any]] = json.loads(Path(__file__).with_name("wire.json").read_text(encoding="utf-8"))
PRIMITIVES: Final[dict[str, Callable[[object], bool]]] = {
    "string": lambda value: isinstance(value, str),
    "integer": lambda value: isinstance(value, int) and not isinstance(value, bool),
    "number": lambda value: isinstance(value, int | float) and not isinstance(value, bool),
    "boolean": lambda value: isinstance(value, bool),
    "values": lambda value: isinstance(value, dict),
    # Whatever JSON parsed is a value it carries.
    "value": lambda _: True,
}

# The constraints wire.json carries from the Ruby structs, each with how a value breaks it.
CONSTRAINTS: Final[dict[str, tuple[Callable[[Any, Any], bool], str]]] = {
    "min_size": (lambda value, size: len(value) >= size, "shorter than {}"),
    "gteq": (lambda value, least: value >= least, "less than {}"),
    "excludes": (lambda value, key: key not in value, "holds {}"),
    "format": (lambda value, pattern: re.fullmatch(pattern, value) is not None, "not of the form {}"),
}


# A kind of descriptor's reader: the value as the definition reads it, or a Mismatch saying where it departs.
type Loader = Callable[[dict[str, Any], JsonValue, str], object]


class RefusedError(Exception):
    """A well-formed request the server will not run; nothing ran."""


class MismatchError(ValueError):
    """A line made only of values already read or checked breaks the definition: a fault in this package."""


@overload
def read(line: bytes | str) -> FromRuby | Malformed: ...
@overload
def read(line: bytes | str, direction: Literal["from_python"]) -> FromPython | Malformed: ...
def read(
    line: bytes | str,
    direction: Literal["from_ruby", "from_python"] = "from_ruby",
) -> FromRuby | FromPython | Malformed:
    """Read Ruby's line, or one of Python's for the tests, checked against the definition; a broken one as Malformed."""
    try:
        data = cast("JsonValue", json.loads(line, object_pairs_hook=_distinct, parse_constant=_constant))
    except ValueError as error:
        return Malformed(Refused(reason=f"not JSON with distinct keys: {error}"))

    loaded = _load(DEFINITION[direction], data, "")

    if isinstance(loaded, Mismatch):
        request_id = _id(data) if direction == "from_ruby" else None
        kind = data.get("kind") if isinstance(data, dict) else None

        return Malformed(Refused(id=request_id, reason=str(loaded)), kind if isinstance(kind, str) else None)

    return cast("FromRuby | FromPython", loaded)


def line(message: FromPython) -> str | Mismatch:
    """Write `message` as one JSON line, or give where it breaks the definition or holds what JSON cannot carry."""
    data = dump(message)
    loaded = _load(DEFINITION["from_python"], data, "")

    if isinstance(loaded, Mismatch):
        return loaded

    try:
        return json.dumps(data, allow_nan=False, ensure_ascii=False)
    except (TypeError, ValueError) as error:
        return Mismatch("", f"holds what JSON cannot carry ({error})")


def line_or_raise(message: FromPython) -> str:
    """Write a line made only of values already read or checked, raising MismatchError should it break all the same."""
    written = line(message)

    if isinstance(written, Mismatch):
        raise MismatchError(str(written))

    return written


def dump(view: object) -> JsonValue:
    """Turn a typed view into JSON values, its absent keys left out."""
    if isinstance(view, list):
        return [dump(item) for item in cast("list[object]", view)]

    if dataclasses.is_dataclass(view) and not isinstance(view, type):
        present = ((key.name, getattr(view, key.name)) for key in dataclasses.fields(view))

        return {name: dump(value) for name, value in present if value is not None}

    return cast("JsonValue", view)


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
    loader = LOADERS.get(descriptor["type"])

    if loader is None:
        message = f"wire.json holds a descriptor this reader does not know: {descriptor}"

        raise ValueError(message)

    return loader(descriptor, value, path)


def _tagged(descriptor: dict[str, Any], value: JsonValue, path: str) -> object:
    tag: str = descriptor["tag"]
    by_tag: dict[str, str] = descriptor["shapes"]
    kind = value.get(tag) if isinstance(value, dict) else None

    if not isinstance(kind, str) or kind not in by_tag:
        return Mismatch(path, f"no {tag} the wire has")

    return _view(by_tag[kind], value, path)


def _shape(descriptor: dict[str, Any], value: JsonValue, path: str) -> object:
    return _view(descriptor["name"], value, path)


def _array(descriptor: dict[str, Any], value: JsonValue, path: str) -> object:
    if not isinstance(value, list):
        return Mismatch(path, "not an array")

    loaded: list[object] = []

    for index, item in enumerate(value):
        each = _load(descriptor["items"], item, f"{path}[{index}]")

        if isinstance(each, Mismatch):
            return each

        loaded.append(each)

    return loaded


def _map(descriptor: dict[str, Any], value: JsonValue, path: str) -> object:
    if not isinstance(value, dict):
        return Mismatch(path, "not an object")

    loaded: dict[str, object] = {}

    for key, item in value.items():
        where = f"{path}.{key}"
        name = _load(descriptor["keys"], key, where)
        each = _load(descriptor["values"], item, where)

        if isinstance(name, Mismatch):
            return name

        if isinstance(each, Mismatch):
            return each

        loaded[key] = each

    return loaded


def _union(descriptor: dict[str, Any], value: JsonValue, path: str) -> object:
    mismatches: list[Mismatch] = []

    for form in descriptor["of"]:
        loaded = _load(form, value, path)

        if not isinstance(loaded, Mismatch):
            return loaded

        mismatches.append(loaded)

    # The form the value went furthest into is the one it meant.
    deepest = max(mismatches, key=lambda mismatch: len(mismatch.path))

    return deepest if len(deepest.path) > len(path) else Mismatch(path, "matches none of its forms")


def _enum(descriptor: dict[str, Any], value: JsonValue, path: str) -> object:
    allowed: list[str] = descriptor["values"]

    return value if value in allowed else Mismatch(path, f"not one of {', '.join(allowed)}")


def _primitive(descriptor: dict[str, Any], value: JsonValue, path: str) -> object:
    primitive = descriptor["type"]

    if not PRIMITIVES[primitive](value):
        return Mismatch(path, f"not {primitive}")

    for name, bound in descriptor.get("constraints", {}).items():
        holds, problem = CONSTRAINTS[name]

        if not holds(value, bound):
            return Mismatch(path, problem.format(bound))

    return value


def _view(name: str, value: JsonValue, path: str) -> object:
    if not isinstance(value, dict):
        return Mismatch(path, f"not an object ({name})")

    keys: dict[str, Any] = DEFINITION["shapes"][name]
    unknown = sorted(set(value) - set(keys))

    if unknown:
        return Mismatch(path, f"{name} has no key {unknown[0]}")

    loaded: dict[str, object] = {}

    for key, rule in keys.items():
        if key in value:
            each = _load(rule["value"], value[key], f"{path}.{key}" if path else key)

            if isinstance(each, Mismatch):
                return each

            loaded[key] = each
        elif rule["required"] and "default" not in rule:
            return Mismatch(path, f"{name} needs {key}")

    return VIEWS[name](**loaded)


# Each kind of descriptor's loader, by its type, after the loaders it names.
LOADERS: Final[dict[str, Loader]] = {
    "tagged": _tagged,
    "shape": _shape,
    "union": _union,
    "array": _array,
    "map": _map,
    "enum": _enum,
    **dict.fromkeys(PRIMITIVES, _primitive),
}


def _id(data: JsonValue) -> int | None:
    match data:
        case {"id": int() as request_id} if not isinstance(request_id, bool) and request_id >= 1:
            return request_id
        case _:
            return None
