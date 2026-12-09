"""Every rule for a value crossing the wire: Python's values as JSON, outputs included, and Examples into DSPy's."""

import contextlib
import copy
import dataclasses
import functools
import json
import math
import re
from collections.abc import Callable, Iterable, Iterator
from typing import Any, Final, Literal, cast

import dspy
import pydantic
from dspy.experimental import Choice, Noul, Score
from dspy.lm15 import CacheConfig
from pydantic.fields import FieldInfo
from pydantic_core import to_json

from dspy_rb.wire import shapes
from dspy_rb.wire.lines import RefusedError
from dspy_rb.wire.shapes import CustomType, Ended, Example, Field, JsonValue, MetricScore, ToolArg, TraceStep, Typed

# The attribute naming each leaf the gem builds as DSPy's named_predictors does; DSPy's deepcopy keeps it.
NAMED: Final = "dspy_rb_name"

# DSPy's own types Ruby holds as its own, by name, each made again from what JSON carried of it.
TYPES: Final[dict[str, Callable[[Any], object]]] = {
    "Reasoning": lambda content: dspy.Reasoning(content=content),
    "History": lambda fields: dspy.History(**fields),
    "Image": dspy.Image.model_validate,
    "Audio": dspy.Audio.model_validate,
    "File": dspy.File.model_validate,
    "Prediction": lambda fields: dspy.Prediction(**fields),
    "ToolCalls": lambda fields: _tool_calls(fields),
    "Noul": Noul.model_validate,
    "Score": Score.model_validate,
    "Choice": Choice.model_validate,
}

# DSPy's own Noul[...], Score[...], Choice[...] and Literal[...], each by its kind's name alone.
DECLARED: Final[dict[str, object]] = {"Noul": Noul, "Score": Score, "Choice": Choice, "Literal": Literal}

# A word of a type as the gem writes one, its declared types' names aside.
WORD: Final = re.compile(shapes.ANNOTATION_WORDS)

# The name of the Ruby class a record crosses back as, on each model of a record, which a dump and a repr leave out.
RUBY: Final = "__dspy_rb_ruby__"


# A record Ruby made, by its class's name: its fields held as given, which its field's own model takes in a call.
@functools.cache
def _ruby_made(ruby: str) -> type[pydantic.BaseModel]:
    return _ruby_model(ruby, pydantic.ConfigDict(extra="allow"), {})


# A pydantic model named as the Ruby class `ruby`, which its records cross back as.
def _ruby_model(ruby: str, config: pydantic.ConfigDict | None, fields: dict[str, Any]) -> type[pydantic.BaseModel]:
    model: type[pydantic.BaseModel] = pydantic.create_model(ruby.rpartition("::")[2], __config__=config, **fields)

    setattr(model, RUBY, ruby)

    return model


# A signature's fields by name, as DSPy holds them.
type Fields = dict[str, FieldInfo]

# DSPy's trace: each predictor's call, with its inputs and its prediction (dspy/predict/predict.py:247-251).
type Trace = list[tuple[dspy.Predict, dict[object, object], dspy.Prediction]]


def outputs(prediction: dspy.Prediction) -> dict[str, JsonValue]:
    """Give the prediction's fields as JSON values; one JSON cannot carry fails the call, naming where."""
    # Raw items: toDict() would turn a Reasoning into a dict.
    return {name: value(item, f"output {name}") for name, item in prediction.items()}


def typed(fields: dspy.Prediction | dspy.Example | dict[str, object] | None) -> list[Typed] | None:
    """Give where a prediction's, an example's or a call's fields hold DSPy's own types, at any depth, else None."""
    found = [] if fields is None else list(_typed(dict(fields.items()), ()))

    return found or None


def retyped(item: JsonValue, types: list[Typed] | None) -> object:
    """Give `item` with each value `types` names, at any depth, the item too, as DSPy's own type, as Python holds it."""
    # In a list, so a type at the item itself has a place to go.
    held = [copy.deepcopy(item)]

    for each in types or []:
        *within, last = [0, *each.path]
        place: Any = functools.reduce(lambda found, key: found[key], within, cast("Any", held))

        # DSPy's own type by its name, else a record Ruby made, held by its fields until its field's model takes them.
        place[last] = (TYPES.get(each.type) or _ruby_made(cast("str", each.ruby)).model_validate)(place[last])

    return held[0]


def declared_types(fields: Iterable[Field | ToolArg]) -> dict[str, object]:
    """Give each type the fields declare, made from its data in order, by the name their annotations give it."""
    built: dict[str, object] = {}

    for name, each in (pair for field in fields for pair in (field.custom_types or {}).items()):
        built[name] = built.get(name) or (_record(each, built) if each.kind == "Record" else _made(each))

    return built


def refuse_unwritten(declared: Field | ToolArg | shapes.RecordField, known: Iterable[str] = ()) -> None:
    """Refuse a type the gem doesn't write, before DSPy reads it, naming the field alone, never its text."""
    words = re.findall(r"[^\[\], ]+", declared.type or "")
    noun = "argument" if isinstance(declared, ToolArg) else "field"
    names = {*known, *(() if isinstance(declared, shapes.RecordField) else declared.custom_types or {})}

    # Its custom_types keys are of the gem's form, which the reader checked.
    if any(not WORD.fullmatch(each) and each not in names for each in words):
        reason = f"the {noun} {declared.name} has a name or type ruby-on-dspy doesn't write"

        raise RefusedError(reason)


def declared(inputs: dict[str, object], fields: dict[str, FieldInfo]) -> dict[str, object]:
    """Give `inputs` with each decision made again as its field's declared class, which DSPy checks it against."""
    return {name: _declared(each, fields.get(name)) for name, each in inputs.items()}


def refill(inputs: dict[int, dict[str, object]], ended: list[Ended] | None) -> None:
    """Refill in place each list or dict a call's inputs hold, as Ruby's code ended it; one that fails stays as sent."""
    for each in ended or []:
        with contextlib.suppress(Exception):
            fresh = cast("dict[str, object]", retyped({"value": each.value}, each.typed))["value"]

            for given in each.inputs:
                _refilled(inputs.get(given.request, {}).get(given.name), fresh)


def value(item: object, path: str) -> JsonValue:
    """Give `item` as the JSON value Ruby reads; anything JSON cannot carry raises ValueError, naming `path`."""
    # A prompt cache goes by the fields set, as DSPy saves one (clients/lm.py:504-507).
    if isinstance(item, CacheConfig):
        item = {name: each for name, each in dataclasses.asdict(item).items() if each is not None}

    match item:
        # Reasoning is str-like: adapters treat it as its text (dspy/adapters/types/reasoning.py:14-22).
        case dspy.Reasoning():
            return item.content
        case pydantic.BaseModel() | dspy.Prediction():
            carried = _carried(item)

            # A medium or a Prediction comes carried as its fields.
            return value(carried.model_dump(mode="json") if isinstance(carried, pydantic.BaseModel) else carried, path)
        case float() if not math.isfinite(item):
            message = f"{path} is {item}, which JSON cannot carry"

            raise ValueError(message)
        case str() | int() | float() | None:
            return item
        case list() | tuple():
            members = cast("list[object] | tuple[object, ...]", item)

            return [value(member, f"{path}[{index}]") for index, member in enumerate(members)]
        case set() | frozenset():
            return _sorted(list(cast("set[object] | frozenset[object]", item)), path)
        case dict():
            return _fields(cast("dict[object, object]", item), path)
        case _:
            message = f"{path} is {_kind(item)}, which JSON cannot carry"

            raise ValueError(message)


def example(description: Example, fields: Fields | None = None) -> dspy.Example:
    """Give DSPy's own Example for a wire one, its values made as `fields` declare them, its input keys when given."""
    # The record as the base, since Example(**record) takes a field named base for one (primitives/example.py:91-126).
    built = dspy.Example(declared(cast("dict[str, Any]", retyped(description.record, description.typed)), fields or {}))

    return built if description.input_keys is None else built.with_inputs(*description.input_keys)


def declaring(program: dspy.Module, description: shapes.Predictor | shapes.RubyProgram) -> Fields:
    """Give the fields a predictor's examples are made by, as its calls' inputs are; a Ruby program's none."""
    return {} if isinstance(description, shapes.RubyProgram) else program.named_predictors()[0][1].signature.fields


def wire_example(example: dspy.Example | dict[str, object]) -> Example:
    """Give a DSPy Example as it crosses: every field in order, dspy_ ones too, and its input keys, sorted, once set."""
    # A demo DSPy loads from a file stays a dict, with no input keys (dspy/predict/predict.py:113-116).
    if isinstance(example, dict):
        return Example(record={name: value(item, name) for name, item in example.items()}, typed=typed(example))

    record = {name: value(item, name) for name, item in example.items(include_dspy=True)}

    # DSPy has no reader of the input keys, which it holds as a set (primitives/example.py:109, 252).
    keys = example._input_keys  # noqa: SLF001 - the one place they are held.

    return Example(record=record, input_keys=None if keys is None else sorted(keys), typed=typed(example))


def trace(steps: Trace) -> list[TraceStep]:
    """Give DSPy's trace as it crosses: each step's predictor by the name the gem gave it, its inputs and outputs."""
    return [
        TraceStep(
            predictor=getattr(leaf, NAMED, None),
            inputs=_fields(inputs, "trace"),
            outputs=outputs(made),
            typed=typed({"inputs": inputs, "outputs": dict(made.items())}),
        )
        for leaf, inputs, made in steps
    ]


def score(item: object) -> MetricScore:
    """Give a metric's score as it crosses: a Prediction's fields, or the value itself."""
    if isinstance(item, dspy.Prediction):
        return MetricScore(prediction=outputs(item))

    return MetricScore(value=value(item, "score"))


# Each by the keys and indexes JSON carries it at, as Ruby finds its own; a History or Prediction after what it holds.
def _typed(item: object, path: tuple[str | int, ...]) -> Iterator[Typed]:
    match item:
        case dspy.Reasoning() | dspy.Image() | dspy.Audio() | dspy.File() | Noul() | Score() | Choice():
            yield Typed(path=[*path], type=_named(item))
        case dspy.Prediction():
            yield from _typed(dict(item.items(include_dspy=True)), path)
            yield Typed(path=[*path], type="Prediction")
        # A History's messages, a ToolCalls' results and a record's fields, then the model itself.
        case pydantic.BaseModel():
            yield from _typed(dict(item), path)

            if isinstance(item, dspy.History | dspy.ToolCalls):
                yield Typed(path=[*path], type=cast("Literal['History', 'ToolCalls']", type(item).__name__))
            elif hasattr(item, RUBY):
                yield Typed(path=[*path], type="Record", ruby=getattr(item, RUBY))
        case dict():
            for key, each in cast("dict[object, object]", item).items():
                yield from _typed(each, (*path, _key(key, "typed")))
        case list() | tuple():
            for index, each in enumerate(cast("list[object] | tuple[object, ...]", item)):
                yield from _typed(each, (*path, index))
        case _:
            return


# Made from its dump by the field's own class, as DSPy's type check wants (predict/predict.py:212-229); else as it was.
def _declared(item: object, field: FieldInfo | None) -> object:
    declared = None if field is None else field.annotation

    if isinstance(item, Noul | Score | Choice) and isinstance(declared, type) and issubclass(declared, type(item)):
        # One the field's class refuses goes as given, for DSPy's own warning, as DSPy by hand sends it.
        with contextlib.suppress(pydantic.ValidationError):
            return declared.model_validate(item.model_dump())

    # A record Ruby made, at any depth, as the field's own model, as DSPy by hand gives it.
    return modeled(item, field) if any(each.type == "Record" for each in _typed(item, ())) else item


def modeled(item: object, field: FieldInfo | None) -> object:
    """Give `item` with the records `field` declares made their models, where they reproduce it; else as it was."""
    adapter = pydantic.TypeAdapter[object](cast("Any", None if field is None else field.annotation))

    with contextlib.suppress(pydantic.ValidationError):
        made = adapter.validate_python(item, from_attributes=True)

        # Only where it gives the item's own JSON: a demo saved before its record changed stays DSPy's dict.
        if any(each.type == "Record" for each in _typed(made, ())) and to_json(made) == to_json(item):
            return made

    return item


# By its class's name, a decision by its kind's, since a declared one's is its declaration (types/decision.py:203).
def _named(item: object) -> Literal["Reasoning", "Image", "Audio", "File", "Noul", "Score", "Choice"]:
    kind = next((each for each in (Noul, Score, Choice) if isinstance(item, each)), type(item))

    return cast("Literal['Reasoning', 'Image', 'Audio', 'File', 'Noul', 'Score', 'Choice']", kind.__name__)


# By DSPy's own subscript, each pair a tuple as Noul[...] and Choice[...] take it; DSPy checks the rest.
def _made(declared: CustomType) -> object:
    paired = declared.kind in {"Noul", "Choice"}
    options = tuple(tuple(each) if paired and isinstance(each, list) else each for each in declared.options or [])

    return cast("Any", DECLARED[declared.kind])[options]


# Its fields' types read by DSPy under made-up names, so no field's own name reaches the parser; pydantic makes it.
def _record(declared: CustomType, built: dict[str, object]) -> type[pydantic.BaseModel]:
    fields = declared.fields or []

    for each in fields:
        refuse_unwritten(each, built)

    text = ", ".join(f"f{index}: {each.type}" for index, each in enumerate(fields))

    # Inputs first, then the made-up output, which zip leaves over (dspy/signatures/signature.py:240-242).
    parsed = dspy.make_signature(f"{text} -> output", custom_types=built).fields.values()
    made: dict[str, Any] = {
        each.name: (field.annotation, pydantic.Field(... if each.required else each.default, description=each.desc))
        for each, field in zip(fields, parsed, strict=False)
    }

    return _ruby_model(cast("str", declared.ruby), None, made)


# Its results as a ReAct holds them (dspy/predict/react.py:286-293), which ToolCalls alone keeps as a dict.
def _tool_calls(fields: dict[str, object]) -> dspy.ToolCalls:
    results = fields.get("tool_call_results")
    held = None if results is None else dspy.ToolCallResults.model_validate(results)

    return dspy.ToolCalls.model_validate({**fields, "tool_call_results": held})


# Shallow, from the one fresh value, so the holders share its items as DSPy's do.
def _refilled(held: object, fresh: object) -> None:
    if isinstance(held, list) and isinstance(fresh, list):
        cast("list[object]", held)[:] = cast("list[object]", fresh)
    elif isinstance(held, dict) and isinstance(fresh, dict):
        kept = cast("dict[object, object]", held)

        kept.clear()
        kept.update(cast("dict[object, object]", fresh))


# A Prediction by its fields, a medium by its round-trip ones, since a history dumps either as text (base_type.py:84).
def _carried(item: object) -> object:
    match item:
        case dspy.Prediction():
            return _carried(dict(item.items(include_dspy=True)))
        case dspy.Image() | dspy.Audio() | dspy.File():
            return item.model_dump(mode="json", round_trip=True)
        case pydantic.BaseModel():
            return item.model_copy(update={name: _carried(getattr(item, name)) for name in type(item).model_fields})
        case dict():
            return {key: _carried(each) for key, each in cast("dict[object, object]", item).items()}
        case list():
            return [_carried(each) for each in cast("list[object]", item)]
        case _:
            return item


# A set's order changes with the hash seed, as HotPotQA's gold_titles do (dspy/datasets/hotpotqa.py:39, 63).
def _sorted(members: list[object], path: str) -> list[JsonValue]:
    try:
        ordered = sorted(cast("list[Any]", members))
    except TypeError:
        # Items of more than one type have no order of their own; their JSON texts do.
        ordered = sorted(members, key=lambda member: json.dumps(value(member, path), sort_keys=True))

    return [value(member, f"{path}[{index}]") for index, member in enumerate(ordered)]


def _fields(item: dict[object, object], path: str) -> dict[str, JsonValue]:
    fields: dict[str, JsonValue] = {}

    for key, each in item.items():
        name = _key(key, path)

        # 1 and "1" are one key once written, and neither may be dropped for the other.
        if name in fields:
            message = f"{path} has two keys JSON writes as {name}"

            raise ValueError(message)

        fields[name] = value(each, f"{path}.{name}")

    return fields


def _key(key: object, path: str) -> str:
    if isinstance(key, str):
        return key

    # JSON writes these keys as their own text, and has no text for any other.
    if key is None or isinstance(key, int | float):
        return json.dumps(key)

    message = f"{path} has a key that is {_kind(key)}, which JSON cannot carry"

    raise ValueError(message)


def _kind(item: object) -> str:
    # Its type as a message names it, with its article, never the item itself.
    name = type(item).__name__

    return f"{'an' if name[:1].lower() in 'aeiou' else 'a'} {name}"
