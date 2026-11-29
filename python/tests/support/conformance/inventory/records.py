"""The inventory as examples.json holds it: one record for each example that is no output, its empty facts left out."""

from typing import Final

from tests.support.conformance.inventory.analysis import Example, Needs

type Json = str | int | float | bool | None | list[Json] | dict[str, Json]

SITE: Final = "https://dspy.ai"


def record(example: Example, tag: str) -> dict[str, Json]:
    """Give `example`'s facts by examples.json's names, a page as its URL and a file of DSPy's by the tag it is at."""
    source = f"{example.file}:{example.line}"
    earlier = example.needs_with_earlier_blocks
    facts: dict[str, Json] = {
        "id": example.id,
        "scope": example.scope,
        "page": _url(example.page),
        "source": f"stanfordnlp/dspy@{tag}:{source}" if example.file.startswith(("docs/", "dspy/")) else source,
        "cell": example.cell,
        "docstring_of": example.docstring_of,
        "shown_on": [_url(page) for page in example.shown_on] or None,
        "role": example.role,
        "summary": example.summary,
        "features": list(example.features),
        "needs": _needs(example.needs),
        "needs_with_earlier_blocks": _needs(earlier) if earlier != example.needs else None,
        "self_contained": example.self_contained,
        "continues": {name: list(names) for name, names in example.continues.items()} or None,
        "undefined_names": list(example.undefined_names) or None,
        "gem_coverage_own": example.coverage,
        "gem_coverage": example.effective_coverage,
        "additions_required": list(example.effective_additions),
        "cannot_run_because": list(example.effective_cannot) or None,
        "deterministic_under_stand_in": example.deterministic,
        "nondeterministic_because": list(example.deterministic_why) or None,
        "model_calls": example.model_calls,
        "setup_note": example.setup_note,
        "notes": list(example.notes) or None,
        "shown_output_lines": list(example.shown_output_lines) if example.shown_output_lines is not None else None,
    }

    return {name: value for name, value in facts.items() if value is not None}


# Each list, then the GPU.
def _needs(needs: Needs) -> dict[str, Json]:
    shown: dict[str, Json] = {name: list[Json](values) for name, values in needs.lists.items()}

    shown["gpu"] = needs.gpu

    return shown


def _url(page: str) -> str:
    return page.replace("/current/", SITE + "/current/") if page.startswith("/current/") else page
