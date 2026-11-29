"""The docs inventory over a small checkout of its own: blocks read, docstrings found, examples analyzed."""

import json
from pathlib import Path

from tests.support.conformance.inventory.analysis import Analysis
from tests.support.conformance.inventory.blocks import read
from tests.support.conformance.inventory.docstrings import Source
from tests.support.conformance.inventory.records import record

PAGE = """# Guide

```python
import dspy

qa = dspy.Predict("question -> answer")
```

```python
qa(question="Why?")
```

```text
Prediction(answer='Because.')
```
"""

THING = '''class Thing:
    """A thing.

    >>> Thing()
    """
'''

NOTEBOOK = {
    "cells": [
        {"cell_type": "markdown", "source": ["# A notebook"]},
        {"cell_type": "code", "source": ["!pip install dspy"], "outputs": []},
        {"cell_type": "code", "source": ["print(undefined_name)"], "outputs": [{"text": ["1"]}]},
    ],
}


def checkout(root: Path) -> Path:
    """Write a checkout of one guide page, one API page over a class, and the nav, and give its folder."""
    files = {
        "docs/mkdocs.yml": "nav:\n  - Home: index.md\n  - guide.md\nplugins:\n  - search\n",
        "docs/docs/guide.md": PAGE,
        "docs/docs/api/primitives/Thing.md": "# Thing\n\n::: dspy.Thing\n",
        "dspy/__init__.py": "from dspy.thing import Thing\n",
        "dspy/thing.py": THING,
    }

    for name, text in files.items():
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_text(text)

    return root


def test_each_example_is_numbered_on_its_page_continues_its_names_and_is_judged_by_the_rules(tmp_path: Path) -> None:
    """A later block continues the one defining its names, an output block is shown by the example before it."""
    repo = checkout(tmp_path / "repo")
    notebook = tmp_path / "linked" / "nb" / "nb.ipynb"

    notebook.parent.mkdir(parents=True)
    notebook.write_text(json.dumps(NOTEBOOK, indent=1))

    docblocks, unresolved = Source(repo).blocks()
    analysis = Analysis.of(read(repo / "docs/docs", [notebook]), docblocks, (repo / "docs/mkdocs.yml").read_text())

    # The home page's own examples come first, from the overrides; the nav's pages, then the rest, docstrings last.
    records = {example.id: record(example, "3.5.0") for example in analysis.examples if example.page != "/current/"}
    thing = records["api/primitives/Thing#doc0"]

    assert unresolved == []
    assert list(records) == ["guide#0", "guide#1", "linked:nb#0", "linked:nb#1", "api/primitives/Thing#doc0"]
    assert (records["guide#0"]["features"], records["guide#0"]["gem_coverage"]) == (
        ["string signature", "Predict"],
        "runs",
    )
    assert (records["guide#1"]["continues"], records["guide#1"]["self_contained"]) == ({"guide#0": ["qa"]}, "continues")
    assert records["guide#1"]["shown_output_lines"] == [13]
    assert (thing["docstring_of"], thing["source"]) == ("dspy.Thing", "stanfordnlp/dspy@3.5.0:dspy/thing.py:4")
    assert (records["linked:nb#0"]["role"], records["linked:nb#0"]["cell"]) == ("setup", 1)
    assert (records["linked:nb#1"]["scope"], records["linked:nb#1"]["undefined_names"]) == (
        "linked-community",
        ["undefined_name"],
    )
