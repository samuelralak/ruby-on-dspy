"""Values as JSON, as a conformance case's two sides give them: DSPy's own, and Ruby's program as the gem builds it."""

import functools
import os
from typing import cast

import dspy
import pydantic
from pydantic.fields import FieldInfo

from dspy_rb.server import build
from dspy_rb.server.ruby import Ruby
from dspy_rb.server.traffic import Exchange, Traffic
from dspy_rb.wire import lines
from dspy_rb.wire.channel import Channel
from dspy_rb.wire.shapes import Describe, Pooled

type Json = str | int | float | bool | None | list[Json] | dict[str, Json]


def seen(value: object) -> Json:  # noqa: PLR0911 - one return for each kind of value the docs show.
    """Give `value` as JSON: an Example's and a Prediction's fields in order, a tool by its name, text and arguments."""
    match value:
        case dspy.Prediction():
            return {"Prediction": [[name, seen(each)] for name, each in value.items()]}
        case dspy.Example():
            keys = None if value._input_keys is None else sorted(value._input_keys)  # noqa: SLF001 - DSPy has no reader.

            return {"Example": [[name, seen(each)] for name, each in value.items()], "input_keys": cast("Json", keys)}
        case dspy.Tool():
            return {"Tool": {"name": value.name, "desc": value.desc, "args": seen(value.args)}}
        case dspy.Module():
            return {"Program": _program(value)}
        case pydantic.BaseModel():
            return cast("Json", value.model_dump(mode="json"))
        case dict():
            return {str(key): seen(each) for key, each in cast("dict[object, object]", value).items()}
        case list() | tuple():
            return [seen(each) for each in cast("list[object]", value)]
        case str() | int() | float() | bool() | None:
            return value
        case _:
            message = f"no JSON form for a {type(value).__name__}"

            raise TypeError(message)


def described(line: str) -> Json:
    """Give Ruby's program, from the describe line its side writes, as the gem's own code has DSPy build it."""
    message = lines.read(line)

    if not isinstance(message, Describe):
        reason = f"a describe line, not {type(message).__name__}"

        raise TypeError(reason)

    return seen(build.predictor(message.predictor, _unasked(), lms=None).module)


# Each predictor's signature whole, with its demos, and each ReAct's tools and turn budget, by DSPy's own names.
def _program(module: dspy.Module) -> dict[str, Json]:
    predictors: dict[str, Json] = {name: _predictor(each) for name, each in module.named_predictors()}
    agents: dict[str, Json] = {
        name: {"tools": [seen(tool) for tool in each.tools.values()], "max_iters": each.max_iters}
        for name, each in module.named_sub_modules()
        if isinstance(each, dspy.ReAct)
    }

    return {"predictors": predictors, "react": agents}


def _predictor(predictor: dspy.Predict) -> Json:
    signature = predictor.signature
    fields: list[Json] = [[name, _field(each)] for name, each in signature.fields.items()]

    return {"instructions": signature.__doc__, "fields": fields, "demos": [seen(each) for each in predictor.demos]}


# Its role, type, prefix and description, as DSPy holds them; how it was declared is not among them.
def _field(field: FieldInfo) -> Json:
    extra = cast("dict[str, Json]", field.json_schema_extra)
    annotation = field.annotation

    return {
        "role": extra["__dspy_field_type"],
        "type": annotation.__name__ if isinstance(annotation, type) else str(annotation),
        "prefix": extra["prefix"],
        "desc": extra["desc"],
    }


# What the gem's tool stand-ins hold: reading a program never asks it.
@functools.cache
def _unasked() -> Ruby:
    return Ruby(Channel.opened(*os.pipe()), Traffic(), serve=_unserved)


def _unserved(request: Pooled, exchange: Exchange) -> BaseException | None:
    del request, exchange

    return None
