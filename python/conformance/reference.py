"""DSPy's own docs code, run as each conformance case's reference, on the stand-in provider.

`python reference.py` reads one case a line on stdin: its docs blocks in page order, the code standing in for some of
them, the names a fragment leaves undefined, and the outcomes to give. It writes the outcomes, or why it could not give
them, a line on stdout.
"""

import ast
import doctest
import io
import json
import os
import sys
from collections.abc import Callable
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from typing import Final, TypedDict, cast

import dspy
import pydantic

from dspy_rb.__main__ import LITELLM_OFFLINE

type Json = str | int | float | bool | None | list[Json] | dict[str, Json]

DOCS: Final = Path(__file__).parent / "docs" / f"{dspy.__version__}.json"

# What a session shows its reader: the outcome that holds each value displayed, each one printed, and each error a
# block raised.
SHOWN: Final = "shown"


class LMCase(TypedDict):
    """The LM in force, as the case gives it: the model and DSPy's options."""

    model: str
    options: dict[str, Json]


class Case(TypedDict):
    """One line on stdin."""

    blocks: list[str]
    swaps: dict[str, str]
    given: list[str]
    outcomes: list[str]
    lm: LMCase


def main() -> None:
    """Answer each case on stdin with its outcomes, one line each, on stdout."""
    for name, value in LITELLM_OFFLINE.items():
        os.environ.setdefault(name, value)

    dspy.disable_logging()
    docs = cast("dict[str, dict[str, str]]", json.loads(DOCS.read_text())["blocks"])

    for line in sys.stdin:
        answer = _answer(cast("Case", json.loads(line)), docs)

        sys.stdout.write(json.dumps(answer) + "\n")
        sys.stdout.flush()


def _answer(case: Case, docs: dict[str, dict[str, str]]) -> dict[str, Json]:
    shown: list[Json] = []

    # What a print is given, and each value displayed, as Ruby's translation shows them.
    def show(*values: object, **_: object) -> None:
        shown.extend(map(_seen, values))

    namespace: dict[str, object] = {"dspy": dspy, "print": show}
    codes = [*case["given"], *(case["swaps"].get(block, docs[block]["code"]) for block in case["blocks"])]
    lm = dspy.LM(case["lm"]["model"], **case["lm"]["options"])

    # What DSPy itself writes, an evaluate's progress and table among it, goes nowhere.
    with dspy.context(lm=lm), redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
        for code in codes:
            # As a notebook shows a cell's error and runs the next cell, a doctest the next example.
            try:
                _run(code, namespace, show)
            except Exception as error:  # noqa: BLE001 - what a block raised is shown, by its class.
                shown.append({"raised": type(error).__name__})

    try:
        outcomes: dict[str, Json] = {
            name: shown if name == SHOWN else _seen(namespace[name]) for name in case["outcomes"]
        }
    except (KeyError, TypeError) as error:
        return {"error": f"{type(error).__name__}: {error}"}

    return {"outcomes": outcomes}


# Each top-level statement on its own, as a notebook, a doctest and the interactive interpreter run it: an
# expression's value goes to the display hook, unless it is None.
def _run(code: str, namespace: dict[str, object], display: Callable[[object], None]) -> None:
    sources = [each.source for each in doctest.DocTestParser().get_examples(code)] if ">>>" in code else [code]
    hook = sys.displayhook

    sys.displayhook = lambda value: None if value is None else display(value)

    try:
        for source in sources:
            for statement in ast.parse(source).body:
                compiled = compile(ast.Interactive(body=[statement]), "<docs>", "single")

                exec(compiled, namespace)  # noqa: S102 - running DSPy's own docs code is the reference.
    finally:
        sys.displayhook = hook


# A value as JSON carries it, as the Ruby side's is read: an Example's and a Prediction's fields in order, a program
# by its predictors' raw texts.
def _seen(value: object) -> Json:  # noqa: PLR0911 - one return for each kind of value the docs show.
    match value:
        case dspy.Prediction():
            return {"Prediction": [[name, _seen(each)] for name, each in value.items()]}
        case dspy.Example():
            keys = None if value._input_keys is None else sorted(value._input_keys)  # noqa: SLF001 - DSPy has no reader.

            return {"Example": [[name, _seen(each)] for name, each in value.items()], "input_keys": cast("Json", keys)}
        case dspy.Tool():
            return {"Tool": {"name": value.name, "desc": value.desc, "args": _seen(value.args)}}
        case dspy.Module():
            return {"Program": {name: predictor.signature.__doc__ for name, predictor in value.named_predictors()}}
        case pydantic.BaseModel():
            return cast("Json", value.model_dump(mode="json"))
        case dict():
            return {str(key): _seen(each) for key, each in cast("dict[object, object]", value).items()}
        case list() | tuple():
            return [_seen(each) for each in cast("list[object]", value)]
        case str() | int() | float() | bool() | None:
            return value
        case _:
            message = f"no JSON form for a {type(value).__name__}"

            raise TypeError(message)


if __name__ == "__main__":
    main()
