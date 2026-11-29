"""Each docs example classified: its role, features, needs, continuations, determinism and dspy-rb coverage.

Code is parsed with ast and symtable only, and read as text; nothing from the docs runs.
"""

import re
import symtable
import warnings
from collections import defaultdict
from dataclasses import dataclass, field
from typing import Final, cast

from tests.support.conformance.inventory.blocks import Block
from tests.support.conformance.inventory.docstrings import DocBlock
from tests.support.conformance.inventory.overrides import HOME, OVERRIDES, PAGE_NOTES, Override
from tests.support.conformance.inventory.rules import (
    ADDITION,
    BARE_OPENAI,
    BUILTINS,
    CANNOT,
    DATASET_RE,
    FEATURE_RE,
    FILE_RE,
    IMPORT_RE,
    KEYS,
    OUTPUT_LANGS,
    PROVIDER_RE,
    PY,
    PY_ONLY_LIBS,
    SERVICE_RE,
    SEVERITY,
    SH,
    STDLIB,
)

NAV_ORPHANS: Final = frozenset(
    {
        "/current/deep-dive/data-handling/examples/",
        "/current/deep-dive/data-handling/built-in-datasets/",
        "/current/deep-dive/data-handling/loading-custom-data/",
        "/current/production/",
        "/current/roadmap/",
        "/current/tutorials/dataframe_rlm/cohort_analysis/cohort_analysis_demo/",
    },
)
REDIRECTED: Final = re.compile(r"^/current/learn/")

# The objects whose docstrings a page other than the first to show them defines.
DEFINER: Final = {
    "dspy/primitives/module.py": "/current/api/modules/Module/",
    "dspy/primitives/example.py": "/current/api/primitives/Example/",
}

# The page's place in mkdocs.yml's nav; a page out of it after every page in it.
UNRANKED: Final = 10_000

# The needs an example lists, in the order it lists them, before whether it needs a GPU.
LISTS: Final = ("providers", "keys", "services", "datasets", "files", "python_packages")

DEMO_OPTIMIZERS: Final = frozenset(
    {
        "MIPROv2",
        "BootstrapFewShot",
        "BootstrapFewShotWithRandomSearch",
        "BootstrapFewShotWithOptuna",
        "LabeledFewShot",
        "SIMBA",
        "KNNFewShot",
        "BetterTogether",
    },
)

# What makes DSPy itself run a program and call its metric.
DRIVES: Final = frozenset(
    {
        "compile",
        "Evaluate",
        "Refine",
        "BestOfN",
        "Parallel/batch",
        "GEPA",
        "MIPROv2",
        "BootstrapFewShot",
        "BootstrapFewShotWithRandomSearch",
        "BootstrapFewShotWithOptuna",
        "LabeledFewShot",
        "COPRO",
        "SIMBA",
        "KNNFewShot",
        "BetterTogether",
        "ReAnchor",
    },
)
LM_FEATURES: Final = frozenset(
    {"Predict", "ChainOfThought", "ReAct", "RLM", "Flex", "Refine", "BestOfN", "direct LM call", "Parallel/batch"},
)
SEARCHING: Final = frozenset(
    {
        "GEPA",
        "MIPROv2",
        "SIMBA",
        "COPRO",
        "BootstrapFewShotWithRandomSearch",
        "BetterTogether",
        "BootstrapFewShotWithOptuna",
    },
)


@dataclass
class Needs:
    """What an example needs to run: each list of LISTS by its name, and whether it needs a GPU."""

    lists: dict[str, list[str]]
    gpu: bool = False

    @classmethod
    def none(cls) -> "Needs":
        """Need nothing."""
        return cls({name: [] for name in LISTS})


@dataclass
class Example:
    """One docs example, and what the analysis finds of it."""

    page: str
    file: str
    line: int
    lang: str
    code: str
    kind: str
    scope: str
    role: str
    cell: int | None = None
    output: str = ""
    docstring_of: str | None = None
    shown_on: list[str] = field(default_factory=list[str])
    id: str = ""
    shown_output_lines: list[int] | None = None
    summary: str = ""
    features: list[str] = field(default_factory=list[str])
    needs: Needs = field(default_factory=Needs.none)
    needs_with_earlier_blocks: Needs = field(default_factory=Needs.none)
    parse: str = ""
    continues: dict[str, list[str]] = field(default_factory=dict[str, list[str]])
    undefined_names: list[str] = field(default_factory=list[str])
    self_contained: str = ""
    coverage: str = ""
    setup_note: str | None = None
    additions: list[str] = field(default_factory=list[str])
    cannot_reasons: list[str] = field(default_factory=list[str])
    py_only_libs: list[str] = field(default_factory=list[str])
    deterministic: str = ""
    deterministic_why: list[str] = field(default_factory=list[str])
    notes: list[str] = field(default_factory=list[str])
    model_calls: str | None = None
    effective_coverage: str = ""
    effective_additions: list[str] = field(default_factory=list[str])
    effective_cannot: list[str] = field(default_factory=list[str])
    inherited_notes: set[str] = field(default_factory=set[str])


@dataclass
class _Names:
    """What the examples read so far define: by page, along Getting Started's walkthrough, and only by import."""

    by_page: defaultdict[str, dict[str, str]] = field(default_factory=lambda: defaultdict[str, dict[str, str]](dict))
    series: dict[str, str] = field(default_factory=dict[str, str])
    imported: dict[str, set[str]] = field(default_factory=dict[str, set[str]])
    packages: defaultdict[str, dict[str, str]] = field(default_factory=lambda: defaultdict[str, dict[str, str]](dict))


@dataclass
class Analysis:
    """The docs' examples in the site's order, each analyzed by the rules and the overrides."""

    examples: list[Example]
    series: list[str]
    names: _Names = field(default_factory=_Names)

    @classmethod
    def of(cls, blocks: list[Block], docblocks: list[DocBlock], mkdocs: str) -> "Analysis":
        """Order and number every block, home page and docstring example as the site does, then analyze each."""
        nav = _nav(mkdocs)
        rank = {page: place for place, page in enumerate(nav)}
        records = [*_home(), *(_block(block) for block in blocks), *_docstrings(docblocks)]

        records.sort(key=lambda record: (rank.get(record.page, UNRANKED), record.kind == "docstring"))

        # Getting Started is one walkthrough: later pages use names earlier pages define.
        series = [page for page in nav if page.startswith("/current/getting-started/")]
        analysis = cls(_numbered(records), [*series, "/current/diving-deeper/saving-and-loading/"])

        analysis.run()

        return analysis

    @property
    def ids(self) -> dict[str, Example]:
        """Each example by its id."""
        return {example.id: example for example in self.examples}

    def run(self) -> None:
        """Analyze each example in order, then what each inherits from those it continues."""
        for example in self.examples:
            self._own(example)

        ids = self.ids

        for example in self.examples:
            if example.coverage in {"setup", "illustrative"}:
                example.effective_coverage = example.coverage
                example.effective_additions = []
                example.effective_cannot = []
                continue

            coverage, additions, cannot = self._effective(example, ids)

            if coverage == "runs" and additions:
                coverage = "needs-addition"

            example.effective_coverage = coverage
            example.effective_additions = sorted(additions)
            example.effective_cannot = sorted(cannot)
            example.notes = example.notes + sorted(example.inherited_notes)
            example.inherited_notes = set()

        _inherit_determinism(self.examples, ids)
        self._earlier_needs(ids)
        _estimate_calls(self.examples)

    def _own(self, example: Example) -> None:
        override = _override(example.page, example.id)

        example.role = override.get("role", example.role)
        features = _detect(example.code) if example.role != "setup" else []
        features = [each for each in features if each not in override.get("drop_features", [])]

        example.features = features + override.get("add_features", [])
        example.needs = _needs_of(example.code, example.features)

        for name, values in override.get("needs", {}).items():
            example.needs.lists[name] = sorted(set(example.needs.lists.get(name, []) + values))

        self._continuity(example, override)
        _coverage(example, override)
        _determinism(example, override)

        shown = _clean(example.code, "doctest") if example.lang == "doctest" else example.code
        summarized = _summarize(shown, _language(example), example.features)
        named = (example.docstring_of.replace("dspy.", "") + ": ") if example.docstring_of else ""

        example.summary = override.get("summary") or named + summarized
        example.notes = list(override.get("notes", [])) + _notes(example.features)
        example.model_calls = override.get("calls")

    def _continuity(self, example: Example, override: Override) -> None:
        deps: dict[str, list[str]] = {}
        undefined: list[str] = []
        parsed = _names_of(_clean(example.code, example.lang)) if example.role == "example" else None
        names = self.names

        if parsed:
            defined, free, imported = parsed

            free.discard("dspy")

            for name in sorted(free):
                source = names.by_page[example.page].get(name) or (
                    names.series.get(name) if example.page in self.series else None
                )

                if source:
                    deps.setdefault(source, []).append(name)
                else:
                    undefined.append(name)

            # Code inside a notebook's Markdown cell is an aside (an optional MLflow step, say), not the run.
            for name in defined if example.kind != "nb-md-fence" else ():
                names.by_page[example.page][name] = example.id
                names.imported.setdefault(example.id, set())

                if name in imported:
                    names.imported[example.id].add(name)

                if example.page in self.series:
                    names.series[name] = example.id

            used = [
                package
                for name in free
                if (package := names.packages[example.page].get(name)) is not None and package in PY_ONLY_LIBS
            ]

            names.packages[example.page].update(_import_packages(example.code))
            example.needs.lists["python_packages"] = sorted(set(example.needs.lists["python_packages"]) | set(used))

        example.parse = "ok" if parsed else ("n/a" if example.role != "example" else "fragment (does not parse)")
        example.continues = dict(deps)
        example.undefined_names = [name for name in undefined if name not in override.get("defined_elsewhere", [])]

        if override.get("continues"):
            example.continues.update(override.get("continues", {}))

        if example.continues:
            example.self_contained = "continues"
        elif example.undefined_names or example.parse.startswith("fragment"):
            example.self_contained = "fragment"
        else:
            example.self_contained = "yes"

        example.self_contained = override.get("self_contained", example.self_contained)

    def _transitive_features(self, example: Example, ids: dict[str, Example], seen: set[str] | None = None) -> set[str]:
        seen = seen if seen is not None else set()

        if example.id in seen:
            return set()

        seen.add(example.id)
        found = set(example.features)

        for dep, names in example.continues.items():
            continued = ids.get(dep)

            if continued and not set(names) <= self.names.imported.get(dep, set()):
                found |= self._transitive_features(continued, ids, seen)

        return found

    def _effective(
        self,
        example: Example,
        ids: dict[str, Example],
        seen: set[str] | None = None,
    ) -> tuple[str, set[str], set[str]]:
        seen = seen or set()

        if example.id in seen:
            return example.coverage, set(example.additions), set(example.cannot_reasons)

        seen.add(example.id)
        coverage, additions, cannot = example.coverage, set(example.additions), set(example.cannot_reasons)

        # DSPy itself runs the program and calls the metric: a Ruby forward or metric is called back.
        if set(example.features) & DRIVES and example.role == "example":
            additions |= self._driven(example, ids)

        for dep, names in example.continues.items():
            continued = ids.get(dep)

            if not continued or continued.coverage in {"setup", "illustrative"}:
                continue

            if set(names) <= self.names.imported.get(dep, set()):
                continue

            dep_coverage, dep_additions, dep_cannot = self._effective(continued, ids, seen)
            additions |= dep_additions
            dep_cannot, dep_coverage = _inherited(example, dep, names, (dep_coverage, dep_additions, dep_cannot))
            cannot |= dep_cannot

            if SEVERITY.get(dep_coverage, 0) >= SEVERITY["needs-addition"] and SEVERITY.get(
                dep_coverage,
                0,
            ) > SEVERITY.get(coverage, 0):
                coverage = dep_coverage

        if (
            "compile" in example.features
            and not any(each.startswith("Optimizer:") for each in additions)
            and not cannot
        ):
            additions.add("Optimizer: unnamed teleprompter (.compile)")

        if coverage in {"runs", "runs-ruby-port"} and additions:
            coverage = "needs-addition"

        return coverage, additions, cannot

    def _driven(self, example: Example, ids: dict[str, Example]) -> set[str]:
        added: set[str] = set()
        transitive = self._transitive_features(example, ids)

        if "custom Module" in transitive or re.search(r"evaluate\w*\(\s*safe_\w+", example.code):
            added.add("Ruby program callbacks (DSPy runs a Ruby forward)")

        user_metric = re.search(
            r"(metric|reward_fn)\s*=\s*(?!dspy\.evaluate|SemanticF1|answer_exact_match|gsm8k_metric|dataset\.metric"
            r"|None)[A-Za-z_]",
            example.code,
        )
        builtin_only = "built-in metric" in transitive and "metric function" not in transitive

        if (
            "metric function" in transitive
            or (user_metric and not builtin_only)
            or set(example.features) & {"Refine", "BestOfN"}
        ):
            added.add("Ruby metric and reward callbacks")

        # Few-shot optimizers write demos into the predictors.
        if set(example.features) & DEMO_OPTIMIZERS and not re.search(
            r"max_bootstrapped_demos\s*=\s*0[\s\S]*max_labeled_demos\s*=\s*0",
            example.code,
        ):
            added.add("Demos (few-shot examples on predictors)")

        return added

    def _needs_with_earlier(
        self,
        example: Example,
        ids: dict[str, Example],
        seen: set[str] | None = None,
    ) -> Needs | None:
        seen = seen if seen is not None else set()

        if example.id in seen:
            return None

        seen.add(example.id)
        found = {name: set(values) for name, values in example.needs.lists.items()}
        gpu = example.needs.gpu

        for dep, names in example.continues.items():
            continued = ids.get(dep)

            if not continued or set(names) <= self.names.imported.get(dep, set()):
                continue

            needed = self._needs_with_earlier(continued, ids, seen)

            if needed is None:
                continue

            gpu = gpu or needed.gpu

            for name, values in needed.lists.items():
                found.setdefault(name, set()).update(values)

        return Needs({name: sorted(values) for name, values in found.items()}, gpu)

    # dspy.configure(lm=...) is global state: later blocks on the page use that LM without naming it.
    def _earlier_needs(self, ids: dict[str, Example]) -> None:
        configured: dict[str, Needs] = {}

        for example in self.examples:
            needed = self._needs_with_earlier(example, ids) or Needs({})
            held = configured.get(example.page) or (configured.get("series") if example.page in self.series else None)

            if held and example.role == "example":
                needed.lists["providers"] = sorted(set(needed.lists["providers"]) | set(held.lists["providers"]))
                needed.lists["keys"] = sorted(set(needed.lists["keys"]) | set(held.lists["keys"]))

            example.needs_with_earlier_blocks = needed

            if "configure" in example.features and example.needs.lists["providers"] and example.kind != "nb-md-fence":
                configured[example.page] = example.needs

                if example.page in self.series:
                    configured["series"] = example.needs


def _home() -> list[Example]:
    return [
        Example(
            page=block["page"],
            file=block["file"],
            line=block["line"],
            lang=block["lang"],
            code=block["code"],
            kind="html",
            scope="nav",
            role="example",
        )
        for block in HOME
    ]


def _block(block: Block) -> Example:
    page = block["page"]

    if REDIRECTED.match(page):
        scope = "redirected"
    elif page in NAV_ORPHANS:
        scope = "live-not-in-nav"
    elif page == "linked:papillon":
        scope = "linked-notebook"
    elif page.startswith("linked:"):
        scope = "linked-community"
    else:
        scope = "nav"

    return Example(
        page=page,
        file=block["file"],
        line=block["line"],
        lang=block["lang"],
        code=block["code"],
        kind=block["kind"],
        scope=scope,
        role=_role_of(block["lang"], block["code"]),
        cell=block.get("cell"),
        output=block.get("output", ""),
    )


# One record for each place in the source, on the page of the object that defines it.
def _docstrings(docblocks: list[DocBlock]) -> list[Example]:
    by_place: dict[tuple[str, int], list[DocBlock]] = {}
    found: list[Example] = []

    for block in docblocks:
        by_place.setdefault((block["source"], block["line"]), []).append(block)

    for (source, line), blocks in by_place.items():
        pages = sorted({block["page"] for block in blocks})
        page = DEFINER.get(source, pages[0])
        page = page if page in pages else pages[0]
        first = blocks[0]
        documented = first["object"]

        if source == "dspy/primitives/module.py" and ".evaluate." in documented:
            documented = "dspy.Module." + documented.rsplit(".", 1)[1]

        if source == "dspy/primitives/example.py" and ".evaluate." in documented:
            documented = "dspy.Example." + documented.rsplit(".", 1)[1]

        found.append(
            Example(
                page=page,
                file=source,
                line=line,
                lang=first["lang"] or "python",
                code=first["code"],
                kind="docstring",
                scope="nav",
                role="example",
                docstring_of=documented,
                shown_on=pages,
            ),
        )

    return found


def _nav(mkdocs: str) -> list[str]:
    files = re.findall(r":\s*([\w./-]+\.md)\s*$|^\s*-\s*([\w./-]+\.md)\s*$", mkdocs.split("plugins:")[0], re.MULTILINE)
    pages: list[str] = []

    for first, second in cast("list[tuple[str, str]]", files):
        stem = re.sub(r"\.md$", "", first or second)
        stem = re.sub(r"(^|/)index$", "", stem)

        pages.append("/current/" + (stem + "/" if stem else ""))

    return pages


# Each page's examples numbered in order, docstrings apart; an output block's line goes to the example before it.
def _numbered(records: list[Example]) -> list[Example]:
    by_page: dict[str, list[Example]] = {}
    examples: list[Example] = []

    for record in records:
        by_page.setdefault(record.page, []).append(record)

    for page, held in by_page.items():
        slug = page.replace("/current/", "").strip("/") or "index"
        blocks = 0
        docstrings = 0
        last: Example | None = None

        for record in held:
            if record.role == "output":
                if last is not None:
                    last.shown_output_lines = [*(last.shown_output_lines or []), record.line]

                continue

            if record.kind == "docstring":
                record.id = f"{slug}#doc{docstrings}"
                docstrings += 1
            else:
                record.id = f"{slug}#{blocks}"
                blocks += 1

            if record.output:
                record.shown_output_lines = [record.line]

            examples.append(record)
            last = record

    return examples


def _role_of(lang: str, code: str) -> str:
    if lang in PY:
        lines = [line.strip() for line in code.split("\n") if line.strip()]
        magic = all(line.startswith(("!", "%", "#")) for line in lines)

        if lines and magic and any(line.startswith(("!", "%")) or "pip install" in line for line in lines):
            return "setup"

        return "example"

    if lang in SH:
        return "setup"

    return "output" if lang in OUTPUT_LANGS or lang else _unlabelled(code)


# A fence with no language: a command, a program's code, or output.
def _unlabelled(code: str) -> str:
    if re.search(r"^\s*(!|%)?pip install|^\s*mlflow (ui|server)|^\s*conda |^\s*git clone", code, re.MULTILINE):
        return "setup"

    called = re.search(r"dspy\.(Predict|ReAct|ChainOfThought)\(|^\s*hop = Hop\(\)", code, re.MULTILINE)

    if called and not code.lstrip().startswith(("[", "Example(", "{", "Prediction(")):
        return "example"

    return "output"


def _override(page: str, example_id: str) -> Override:
    merged: dict[str, object] = dict(PAGE_NOTES.get(page, {}).get("all", {}))

    for name, value in OVERRIDES.get(example_id, {}).items():
        held = merged.get(name)

        if isinstance(value, list) and isinstance(held, list):
            merged[name] = [*cast("list[str]", held), *cast("list[str]", value)]
        else:
            merged[name] = value

    return cast("Override", merged)


def _clean(code: str, lang: str) -> str:
    lines: list[str] = []

    for line in code.split("\n"):
        stripped = line.strip()

        if lang == "doctest":
            if stripped.startswith(">>> ") or stripped == ">>>":
                lines.append(line.split(">>>", 1)[1][1:] if ">>> " in line else "")
            elif stripped.startswith("... ") or stripped == "...":
                lines.append(line.split("...", 1)[1][1:] if "... " in line else "")

            continue

        lines.append("" if stripped.startswith(("!", "%", ">")) else line)

    # A {constructor_code} style placeholder.
    return re.sub(r"\{[a-z_ ]+\}", "None", "\n".join(lines))


def _names_of(code: str) -> tuple[set[str], set[str], set[str]] | None:
    # A docs block's own invalid escape is the docs', and reads the same.
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("ignore", SyntaxWarning)
            top = symtable.symtable(code, "<doc>", "exec")
    except (SyntaxError, ValueError):
        return None

    defined: set[str] = set()
    free: set[str] = set()
    imported: set[str] = set()
    tables = [(top, True)]

    while tables:
        table, is_top = tables.pop(0)

        for symbol in table.get_symbols():
            name = symbol.get_name()
            bound = symbol.is_assigned() or symbol.is_imported() or symbol.is_namespace()

            if is_top:
                if symbol.is_imported() and not symbol.is_assigned() and not symbol.is_namespace():
                    imported.add(name)

                if bound:
                    defined.add(name)

                if symbol.is_referenced() and not bound:
                    free.add(name)
            elif symbol.is_global() and symbol.is_referenced():
                free.add(name)

        tables[:0] = [(child, False) for child in table.get_children()]

    return defined, free - defined - BUILTINS, imported


def _strip_comments(code: str) -> str:
    lines = [line for line in code.split("\n") if not line.lstrip().startswith("#")]

    return "\n".join(re.sub(r"\s+#(?![^'\"]*['\"][^'\"]*$).*$", "", line) for line in lines)


def _detect(code: str) -> list[str]:
    stripped = _strip_comments(code)

    return [name for name, pattern in FEATURE_RE.items() if pattern.search(stripped)]


def _needs_of(code: str, features: list[str]) -> Needs:
    providers: list[str] = []
    keys: list[str] = []

    for found in PROVIDER_RE.finditer(code):
        provider, rest = (found.group(1), found.group(2)) if found.group(1) else (found.group(3), "")

        providers.append(_model(provider, rest))

        if provider in KEYS:
            keys.append(KEYS[provider])

    for found in BARE_OPENAI.finditer(code):
        providers.append("openai/" + found.group(1))
        keys.append("OPENAI_API_KEY")

    files = {group for found in FILE_RE.finditer(code) for group in found.groups() if group}
    packages = {
        (first or second).split(".")[0] for first, second in cast("list[tuple[str, str]]", IMPORT_RE.findall(code))
    }
    lists = {
        "providers": sorted(set(providers)),
        "keys": sorted(set(keys)),
        "services": [name for name, pattern in SERVICE_RE if pattern.search(code)],
        "datasets": [name for name, pattern in DATASET_RE if pattern.search(code)],
        "files": sorted(files),
        "python_packages": sorted(packages - STDLIB),
    }
    gpu = "GPU" in features or "local model provider" in features or "BootstrapFinetune" in features

    return Needs(lists, gpu)


def _model(provider: str, rest: str) -> str:
    if provider == "typesafe":
        return "typesafe:" + rest

    if provider == "pi":
        return "pi (custom engine)"

    if provider == "custom" and rest == "echo":
        return "custom/echo (Python engine)"

    if provider in {"<provider>", "<your_provider>"}:
        return provider + "/" + rest.lstrip("/")

    return provider + ("/" if rest else "") + rest


def _import_packages(code: str) -> dict[str, str]:
    found: dict[str, str] = {}

    for imported in re.finditer(r"^\s*from\s+([\w.]+)\s+import\s+([\w, ()]+)", code, re.MULTILINE):
        for name in re.split(r"[,\s()]+", imported.group(2)):
            if name:
                found[name] = imported.group(1).split(".")[0]

    for imported in re.finditer(r"^\s*import\s+([\w.]+)(?:\s+as\s+(\w+))?", code, re.MULTILINE):
        found[imported.group(2) or imported.group(1).split(".")[0]] = imported.group(1).split(".")[0]

    return found


def _coverage(example: Example, override: Override) -> None:
    if example.role == "setup":
        example.coverage = "setup"
        example.setup_note = _setup_note(example.code)
        example.additions, example.cannot_reasons, example.py_only_libs = [], [], []
        return

    if example.role == "illustrative":
        example.coverage = "illustrative"
        example.additions, example.cannot_reasons, example.py_only_libs = [], [], []
        return

    additions, cannot, python_only = _own_coverage(example)
    additions = sorted(
        set(additions) - set(override.get("drop_additions", [])) | set(override.get("add_additions", [])),
    )
    cannot = sorted(set(cannot) | set(override.get("cannot", [])))
    uses_dspy = bool(re.search(r"\bdspy\b|Predict|ChainOfThought|ReAct|Signature", example.code))

    if cannot:
        coverage = "cannot"
    elif python_only and override.get("py_only_blocks", True):
        coverage = "cannot"
        cannot = [f"depends on Python-only libraries: {', '.join(python_only)}"]
    elif additions:
        coverage = "needs-addition"
    elif not uses_dspy:
        coverage = "runs-ruby-port"
    else:
        coverage = "runs"

    example.coverage = override.get("coverage", coverage)
    example.additions = additions
    example.cannot_reasons = cannot
    example.py_only_libs = python_only


def _setup_note(code: str) -> str:
    if not re.search(r"pip install", code):
        return "an outside command, not DSPy code"

    packages = re.sub(r"(-U|-qU|--upgrade|-q)\s*", "", code)
    pattern = r"\s*[!%>]*\s*(uv )?pip install\s+[\"']?dspy(\[[a-z]+\])?(==[\d.]+)?[\"']?\s*"

    if re.fullmatch(pattern, packages) is not None:
        return "dspy-rb setup installs the pinned DSPy"

    return "installs packages the gem's lock does not hold"


def _own_coverage(example: Example) -> tuple[list[str], list[str], list[str]]:
    features = set(example.features)
    additions: list[str] = []
    cannot: list[str] = []

    for feature in example.features:
        if feature in CANNOT:
            cannot.append(CANNOT[feature])

        added = ADDITION.get(feature)

        if added:
            additions.append(added)

    # Example used only as a data holder in a Ruby loop needs no primitive; with_inputs and friends do.
    if "Example" in features and "Example API" not in features and not features & {"Evaluate", "compile", "demos"}:
        additions = [each for each in additions if each != "Example primitive"]

    python_only = [PY_ONLY_LIBS[each] for each in example.needs.lists["python_packages"] if each in PY_ONLY_LIBS]

    return sorted(set(additions)), sorted(set(cannot)), python_only


def _determinism(example: Example, override: Override) -> None:
    reasons: list[str] = []
    features = set(example.features)
    services = example.needs.lists["services"]
    passive = ("MLflow", "Deno", "FastAPI", "Docker", "an OpenAI-compatible")
    live = [service for service in services if not service.startswith(passive)]

    if services and live and not set(live) <= {"Hugging Face Hub"}:
        reasons.append("live outside service: " + "; ".join(live))

    if "interactive input" in features:
        reasons.append("reads stdin")

    if "clock" in features:
        reasons.append("prints wall-clock times")

    seeded = re.search(r"random\.Random\(\s*\d+\s*\)|random\.seed\(\d+\)|seed\s*=", example.code)

    if "randomness" in features and not seeded:
        reasons.append("unseeded randomness")

    if features & {"GPU", "BootstrapFinetune", "GRPO (Arbor)"}:
        reasons.append("weight training is not deterministic")

    if "Embedder" in features or "Embeddings" in features:
        reasons.append("embedding calls are not covered by a chat stand-in")

    reasons += override.get("nondeterministic", [])

    for kept in override.get("deterministic_ok", []):
        reasons = [reason for reason in reasons if kept not in reason]

    if example.role in {"setup", "illustrative"}:
        example.deterministic = "n/a"
    else:
        example.deterministic = "no" if reasons else "yes"

    example.deterministic_why = reasons


def _language(example: Example) -> str:
    if example.role == "setup":
        return "bash"

    return "python" if example.lang in {"", "doctest"} else example.lang


def _notes(features: list[str]) -> list[str]:
    notes: list[str] = []

    if "api_key in code" in features:
        notes.append("the key goes in DSPyRb.config.env; dspy-rb refuses api_key:")

    if "typed string signature" in features:
        notes.append("typed fields take the Ruby class form (the gem's string form names fields only)")

    if "forward returns non-Prediction" in features:
        notes.append("DSPyRb::Module#forward must return a Prediction; this forward returns a plain value")

    return notes


def _inherited(
    example: Example,
    dep: str,
    names: list[str],
    found: tuple[str, set[str], set[str]],
) -> tuple[set[str], str]:
    coverage, additions, cannot = found

    # Plain code that only drives a Python-only helper is Python-only itself; DSPy code keeps a note.
    python_only = {reason for reason in cannot if reason.startswith("depends on Python-only")}
    passed_as_metric = any(re.search(r"metric\s*=\s*" + re.escape(name) + r"\b", example.code) for name in names)

    if python_only and not passed_as_metric and example.coverage != "runs-ruby-port":
        used = ", ".join(names[:3])

        example.inherited_notes.add(f"uses {used} from {dep}, which is Python-only; a Ruby port changes its results")
        cannot = cannot - python_only

        if coverage == "cannot" and not cannot:
            coverage = "needs-addition" if additions else "runs"

    return cannot, coverage


def _inherit_determinism(examples: list[Example], ids: dict[str, Example]) -> None:
    for example in examples:
        if example.deterministic != "yes":
            continue

        for dep in example.continues:
            continued = ids.get(dep)

            if continued and continued.deterministic == "no":
                root = [why for why in continued.deterministic_why if not why.startswith("inherits")] or [
                    why.split(": ", 1)[1] for why in continued.deterministic_why
                ]

                example.deterministic = "no"
                example.deterministic_why = [
                    *example.deterministic_why,
                    f"inherits from {dep}: " + "; ".join(root)[:160],
                ]
                break


def _estimate_calls(examples: list[Example]) -> None:
    for example in examples:
        if example.model_calls is not None or example.role != "example":
            continue

        features = set(example.features)
        called = re.search(r"\w+\(\s*\w+\s*=", example.code) is not None

        if features & SEARCHING and "compile" in features:
            example.model_calls = "hundreds to thousands (see the page notes)"
        elif "compile" in features:
            example.model_calls = "tens (bootstrapping over the trainset)"
        elif "Evaluate" in features and re.search(r"evaluate\w*\(\s*\w", example.code):
            example.model_calls = "devset size x the program's calls"
        elif "ReAct" in features and called:
            example.model_calls = "2 to max_iters+1 (default 20) per call"
        elif features & LM_FEATURES and called:
            example.model_calls = "1 per predictor call (2 when the chat adapter falls back to JSON)"
        else:
            example.model_calls = "0"


def _summarize(code: str, lang: str, features: list[str]) -> str:
    if lang in SH or not lang:
        return _command(code)

    stripped = _strip_comments(code)
    parts = _declared(code, stripped, features)

    parts += _driving(code, stripped, features, parts)

    if not parts:
        parts = _fallback(code, stripped)

    summary = "; ".join(dict.fromkeys(parts[:5]))

    return summary[0].upper() + summary[1:]


def _command(code: str) -> str:
    first = code.strip().split("\n")[0].lstrip("!%> ").strip()

    if "pip install" in first or "uv pip install" in first:
        packages = re.sub(r"^.*?pip install\s+(-[qU]+\s+|--upgrade\s+|-U\s+)*", "", first)

        return f"Installs {packages[:80]}"

    return f"Runs `{first[:80]}`"


def _declared(code: str, stripped: str, features: list[str]) -> list[str]:
    parts: list[str] = []
    signatures = re.findall(r"class\s+(\w+)\s*\(\s*(?:dspy\.)?Signature\s*\)", code)
    modules = re.findall(r"class\s+(\w+)\s*\(\s*dspy\.Module\s*\)", code)
    models = re.findall(r"class\s+(\w+)\s*\(\s*BaseModel\s*\)", code)
    lms = re.findall(r"dspy\.LM\(\s*(?:model\s*=\s*)?f?['\"]([^'\"]+)['\"]", code)

    if re.search(r"os\.environ\[", code):
        parts.append("sets a variable in the environment")

    if re.search(r"(?<![\w.])input\(", stripped) and "api_key" in stripped.lower() + stripped:
        parts.append("asks for the API key on stdin")

    if lms:
        parts.append("makes LM " + ", ".join(dict.fromkeys(lms)))

    if "configure" in features:
        parts.append("configures DSPy")

    if models:
        parts.append("defines pydantic models " + ", ".join(models[:4]))

    if signatures:
        parts.append("declares signature " + ", ".join(signatures[:4]))

    if modules:
        parts.append("defines module " + ", ".join(modules[:3]))

    kinds: list[str] = [
        kind
        for kind in ("Predict", "ChainOfThought", "ReAct", "RLM", "Flex", "Refine", "BestOfN", "Parallel/batch")
        if kind in features
    ]

    if kinds and not modules:
        parts.append(_built(code, stripped, kinds))

    defined = re.findall(r"^(?:async )?def (\w+)", code, re.MULTILINE)

    if defined and not modules:
        parts.append("defines " + ", ".join(defined[:4]))

    return parts


def _built(code: str, stripped: str, kinds: list[str]) -> str:
    strings = re.findall(r"(?:Predict|ChainOfThought|ReAct|RLM|Flex)\(\s*f?['\"]([^'\"]+)['\"]", code)
    label = ", ".join(kinds) + (f' ("{strings[0][:50]}")' if strings else "")
    calls = re.search(r"^\s*(\w+\s*=\s*)?\w+(\.\w+)?\(\s*\w+\s*=", stripped, re.MULTILINE)
    assigned_only = re.search(r"^\s*\w+\s*=\s*dspy\.\w+\([^)]*\)\s*$", stripped.strip())

    return "builds " + label + (" and calls it" if calls and not assigned_only else "")


# What an example does to the program it builds, each phrase once.
DOINGS: Final = (
    ("dspy.datasets", "loads a dspy dataset"),
    ("HF datasets", "loads a Hugging Face dataset"),
    ("dspy.utils.download", "downloads data"),
    ("GEPA", "optimizes with GEPA"),
    ("MIPROv2", "optimizes with MIPROv2"),
    ("BootstrapFewShot", "optimizes with BootstrapFewShot"),
    ("BootstrapFewShotWithRandomSearch", "optimizes with BootstrapFewShotWithRandomSearch"),
    ("BootstrapFewShotWithOptuna", "optimizes with BootstrapFewShotWithOptuna"),
    ("SIMBA", "optimizes with SIMBA"),
    ("COPRO", "optimizes with COPRO"),
    ("LabeledFewShot", "optimizes with LabeledFewShot"),
    ("KNNFewShot", "optimizes with KNNFewShot"),
    ("BetterTogether", "chains optimizers with BetterTogether"),
    ("ReAnchor", "calibrates with ReAnchor"),
    ("BootstrapFinetune", "finetunes with BootstrapFinetune"),
    ("GRPO (Arbor)", "trains with Arbor GRPO"),
    ("Evaluate", "builds a dspy.Evaluate"),
    ("streamify", "streams outputs"),
    ("acall/aforward", "calls asynchronously"),
    ("configure_cache", "configures the cache"),
    ("callbacks", "adds a callback"),
    ("usage tracking", "reads token usage"),
    ("Example API", "marks inputs on dspy.Example"),
)
MLFLOW: Final = (
    ("set_tracking_uri", "points MLflow at a tracking server"),
    ("autolog", "turns on MLflow autologging for DSPy"),
    ("log_metric", "logs the evaluation to an MLflow run"),
    ("log_model", "logs the program to MLflow"),
    ("load_model", "loads it back from MLflow"),
    ("download_artifacts", "downloads the best program from MLflow"),
)


def _driving(code: str, stripped: str, features: list[str], parts: list[str]) -> list[str]:
    found = [text for key, text in MLFLOW if "mlflow" in code and key in code]

    for feature, text in DOINGS:
        if feature in features and text not in parts and text not in found:
            found.append(text)

    found += _evaluated(stripped, features)
    compiled = re.search(r"(\w+)\s*=\s*(\w+)\.compile\(\s*(\w+)", stripped)

    if compiled and "compile" in features and not any(each.startswith("optimizes") for each in [*parts, *found]):
        found.append(f"compiles {compiled.group(3)} with {compiled.group(2)} into {compiled.group(1)}")

    return found + _saved(stripped)


def _evaluated(stripped: str, features: list[str]) -> list[str]:
    called = re.search(r"^\s*(?:\w+\s*=\s*)?(evaluate\w*)\(\s*([\w.()]+)", stripped, re.MULTILINE)

    if called and "Evaluate" not in features:
        return [f"evaluates {called.group(2)} with the earlier {called.group(1)}"]

    if called and re.search(r"^\s*" + re.escape(called.group(1)) + r"\(\s*\w", stripped, re.MULTILINE):
        return [f"runs it on {called.group(2)}"]

    return []


def _saved(stripped: str) -> list[str]:
    found: list[str] = []

    if re.search(r"\.save\(", stripped):
        if "save_program=True" in stripped:
            found.append("saves the whole program (cloudpickle)")
        elif ".pkl" in stripped:
            found.append("saves state as pickle")
        else:
            found.append("saves the program's state as JSON")

    if re.search(r"dspy\.load\(", stripped):
        found.append("loads a whole saved program")
    elif re.search(r"\.load\(", stripped):
        found.append("loads saved state into a fresh program")

    history = re.search(r"inspect_history\(\s*(?:n\s*=\s*)?(\d*)", stripped)

    if history:
        found.append(f"prints the last {history.group(1) or 1} LM call(s) with inspect_history")

    return found


def _fallback(code: str, stripped: str) -> list[str]:
    parts: list[str] = []
    calls = cast(
        "list[tuple[str, str, str]]",
        re.findall(r"^\s*(?:(\w+)\s*=\s*)?(\w+)\(\s*(\w+)\s*=", stripped, re.MULTILINE),
    )
    prints = re.findall(r"print\(\s*f?['\"]?([^\n]{0,40})", stripped)

    if calls:
        target, function, _ = calls[0]

        parts.append(f"calls {function}" + (f" into {target}" if target else ""))

    if "history.messages" in stripped:
        parts.append("prints the agent's trajectory")

    if prints and not calls:
        parts.append("prints values")

    if re.search(r"\.(set_lm|deepcopy)\(", stripped):
        parts.append("copies the program and sets its LM")

    if not parts:
        first = next(
            (line.strip() for line in code.split("\n") if line.strip() and not line.strip().startswith("#")),
            "",
        )

        parts.append(("runs `" + first[:70] + "`") if first else "comment only")

    return parts
