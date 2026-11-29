"""Build the docs inventory: `python -m tests.support.conformance.inventory --tag 3.5.0 CHECKOUT NOTEBOOK...`.

It reads, never runs, the code of every example in DSPy's docs at a tag, and writes two files in the repo's
spec/fixtures/conformance/:
- `examples.json`, one record for each example: where it is, what it does, what it needs, which earlier
  examples it continues, and what dspy-rb needs to run it, from which `rake conformance:index` writes the index;
- `docs/<tag>.json`, the code of each example on the site, by its id, which the conformance cases run.

The modules, in the order they run:
- `blocks` reads each fenced block of the docs pages, and each cell of a notebook a page links;
- `docstrings` finds the examples in the docstrings each API page renders, by parsing DSPy's source;
- `analysis` numbers them as the site orders them, and applies `rules` (patterns of code and what each finding asks of
  dspy-rb) and `overrides` (facts read by hand);
- `records` gives each as examples.json holds it.

How it was run for DSPy 3.5.0, on Python 3.12 as the repo pins it (`uv run --locked`, from `python/`):
- CHECKOUT: stanfordnlp/dspy at the tag 3.5.0 (4e9db7a83e71), cloned as it is;
- NOTEBOOK: the notebooks the pages link, in this order: Columbia-NLP-Lab/PAPILLON's papillon_tutorial.ipynb (HEAD
  594), cgpotts/cs224u's hw_openqa.ipynb (HEAD 83059c8432d3), saifulhaq95/DSPy-Indic's indicxlni.ipynb (HEAD
  340aedd3d788), then the Colab notebooks 1KZR1sGTp_RLWUJPAiK1FKPKI-Qn9neUm, 1CweVOu0qhTC0yOfW5QkLDRIKuAuWJKEr and
  1GkAQKmw1XQgg5UNzzy8OncRe79V6pADB, each saved as nb.ipynb in a folder of its id; a notebook's folder names its page.
"""

import argparse
import json
from pathlib import Path
from typing import Final

from tests.support.conformance.inventory.analysis import Analysis
from tests.support.conformance.inventory.blocks import read
from tests.support.conformance.inventory.docstrings import Source
from tests.support.conformance.inventory.records import Json, record

FIXTURES: Final = Path(__file__).parents[5] / "spec" / "fixtures" / "conformance"

# The site's own examples: on a page of the navigation, live though out of it, or in the notebook a page is.
SITE: Final = frozenset({"nav", "live-not-in-nav", "linked-notebook"})


def main() -> None:
    """Read the checkout and the notebooks, then write examples.json and the docs' code."""
    parser = argparse.ArgumentParser(prog="python -m tests.support.conformance.inventory")

    parser.add_argument("--tag", required=True)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("notebooks", type=Path, nargs="*")
    arguments = parser.parse_args()
    tag: str = arguments.tag
    checkout: Path = arguments.checkout
    notebooks: list[Path] = arguments.notebooks
    docblocks, unresolved = Source(checkout).blocks()
    blocks = read(checkout / "docs/docs", notebooks)
    analysis = Analysis.of(blocks, docblocks, (checkout / "docs/mkdocs.yml").read_text())
    notice = (checkout / "LICENSE").read_text()
    examples = [example for example in analysis.examples if example.role != "output"]
    code: dict[str, Json] = {
        example.id: {
            "source": f"{example.file}:{example.line}",
            "code": example.code,
            "continues": list[Json](sorted(example.continues)),
        }
        for example in examples
        if example.scope in SITE
    }

    _write(
        FIXTURES / "examples.json",
        {
            "about": f"The docs inventory of DSPy {tag}: one record for each code example in its docs, written "
            "by python -m tests.support.conformance.inventory from stanfordnlp/dspy at the tag, under DSPy's licence "
            "below.",
            "license": notice,
            "examples": [record(example, tag) for example in examples],
        },
    )
    _write(
        FIXTURES / "docs" / f"{tag}.json",
        {
            "about": f"The code of each example on DSPy {tag}'s site, by the docs inventory's id, from "
            "stanfordnlp/dspy at the tag: its docs pages, home page, docstrings and the notebook a page is. Copied "
            "under DSPy's licence below.",
            "license": notice,
            "blocks": code,
        },
    )

    print(f"{len(examples)} examples, {len(code)} on the site; objects no module defines: {unresolved or 'none'}")  # noqa: T201 - what the run made.


def _write(path: Path, value: dict[str, Json]) -> None:
    path.write_text(json.dumps(value, indent=1, ensure_ascii=False) + "\n")


if __name__ == "__main__":
    main()
