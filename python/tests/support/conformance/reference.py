"""DSPy's own docs code, run as each conformance case's reference, on the stand-in provider.

`python reference.py STANDIN` reads a line at a time on stdin and writes one on stdout for each. A case's line gives its
docs blocks in page order, the code standing in for some of them, the names a fragment leaves undefined and the
outcomes to give; its answer is the outcomes and each error a block raised, or why it could not give them. A describe
line gives Ruby's side's program, answered as DSPy builds it through the gem's own code. STANDIN is the stand-in
provider's address and each provider's path under it, as JSON, which every dspy.LM takes.
"""

import ast
import doctest
import importlib.util
import io
import json
import os
import sys
import traceback
from collections.abc import Callable
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from types import ModuleType
from typing import Final, TypedDict, cast

import dspy

from dspy_rb.__main__ import LITELLM_OFFLINE
from dspy_rb.server.facts import scrub
from dspy_rb.wire.shapes import JsonValue as Json


def _beside(name: str) -> ModuleType:
    # By its path beside this file, so no top-level `tests` package elsewhere on the path, as one in site-packages,
    # stands in for the one this file is in.
    spec = importlib.util.spec_from_file_location(f"dspy_rb_conformance_{name}", Path(__file__).with_name(f"{name}.py"))

    if spec is None or spec.loader is None:
        message = f"no {name}.py beside the conformance reference"

        raise ImportError(message)

    module = importlib.util.module_from_spec(spec)

    spec.loader.exec_module(module)

    return module


_SEEN: Final = _beside("seen")
seen: Final = cast("Callable[[object], Json]", _SEEN.seen)
described: Final = cast("Callable[[str], Json]", _SEEN.described)

DOCS: Final = Path(__file__).parents[4] / "spec" / "fixtures" / "conformance" / "docs" / f"{dspy.__version__}.json"
DSPY: Final = Path(dspy.__file__).parent

# What a session shows its reader: the outcome that holds each value displayed, each one printed, and each error a
# block raised.
SHOWN: Final = "shown"


class LMCase(TypedDict):
    """The LM in force, as the case gives it: the model and DSPy's options."""

    model: str
    options: dict[str, Json]


class Case(TypedDict):
    """One case's line on stdin."""

    blocks: list[str]
    swaps: dict[str, str]
    given: list[str]
    outcomes: list[str]
    lm: LMCase


class StandIn(TypedDict):
    """The stand-in provider's address, and the path under it each provider's requests take."""

    address: str
    paths: dict[str, str]


def main() -> None:
    """Answer each line on stdin, a case or a program to describe, with one line on stdout."""
    for name, value in LITELLM_OFFLINE.items():
        os.environ.setdefault(name, value)

    _on_standin(cast("StandIn", json.loads(sys.argv[1])))
    dspy.disable_logging()
    docs = cast("dict[str, dict[str, str]]", json.loads(DOCS.read_text())["blocks"])

    for line in sys.stdin:
        asked = cast("dict[str, object]", json.loads(line))
        describe = asked.get("describe")
        answer = {"described": described(describe)} if isinstance(describe, str) else _answer(cast("Case", asked), docs)

        sys.stdout.write(json.dumps(answer) + "\n")
        sys.stdout.flush()


# Every dspy.LM, a docs block's own among them, takes the stand-in's address with DSPy's cache and retries off, none of
# which reaches a body; lm15 reads no base URL from the environment.
def _on_standin(standin: StandIn) -> None:
    made = dspy.LM.__init__

    def on_the_standin(self: dspy.LM, model: str, **options: object) -> None:
        address = standin["address"] + standin["paths"].get(model.split("/", 1)[0], "")

        made(self, model, **{**options, "api_base": address, "cache": False, "num_retries": 0})

    setattr(dspy.LM, "__init__", on_the_standin)  # noqa: B010 - DSPy's own constructor, which a type cannot reassign.


def _answer(case: Case, docs: dict[str, dict[str, str]]) -> dict[str, Json]:
    shown: list[Json] = []
    raised: list[Json] = []

    # What a print is given, and each value displayed, as Ruby's translation shows them.
    def show(*values: object, **_: object) -> None:
        shown.extend(map(seen, values))

    namespace: dict[str, object] = {"dspy": dspy, "print": show}
    given = [("given", code) for code in case["given"]]
    codes = [*given, *((block, case["swaps"].get(block, docs[block]["code"])) for block in case["blocks"])]
    lm = dspy.LM(case["lm"]["model"], **case["lm"]["options"])

    # What DSPy itself writes, an evaluate's progress and table among it, goes nowhere.
    with dspy.context(lm=lm), redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
        for block, code in codes:
            # As a notebook shows a cell's error and runs the next cell, a doctest the next example.
            try:
                _run(code, namespace, show)
            except Exception as error:  # noqa: BLE001 - what a block raised is shown, by its class.
                record = _raised(block, error)

                shown.append({"raised": record["class"]})
                raised.append(record)

    try:
        outcomes: dict[str, Json] = {
            name: shown if name == SHOWN else seen(namespace[name]) for name in case["outcomes"]
        }
    except (KeyError, TypeError) as error:
        return {"error": f"{type(error).__name__}: {error}"}

    return {"outcomes": outcomes, "raised": raised}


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


# An error by its block and class, with its message, as Ruby's side reads Python's, when it came out of DSPy's code:
# the docs' own code raises a language's error, whose words are that language's.
def _raised(block: str, error: Exception) -> dict[str, Json]:
    record: dict[str, Json] = {"block": block, "class": type(error).__name__}

    if any(Path(frame.filename).is_relative_to(DSPY) for frame in traceback.extract_tb(error.__traceback__)):
        record["message"] = scrub(str(error))

    return record


if __name__ == "__main__":
    main()
