"""The code examples in the docstrings DSPy's API pages render, found by parsing DSPy's source, never importing it."""

import ast
import re
import textwrap
from collections.abc import Iterator
from dataclasses import dataclass, field
from pathlib import Path
from typing import Final, TypedDict

# Imported inside a try block, which the walk does not follow.
ALIASES: Final = {"dspy.GEPA": "dspy.teleprompt.gepa.gepa.GEPA"}

FENCE: Final = re.compile(r"^\s*```\s*([A-Za-z]*)\s*$")
CLOSING: Final = re.compile(r"^\s*```\s*$")

# How far a chain of imports and assignments is followed before a name counts as unresolved.
DEPTH: Final = 12

type Definition = ast.ClassDef | ast.FunctionDef | ast.AsyncFunctionDef

# A module by its dotted name, and what defines a name in it: a class or function, or none for the module itself.
type Found = tuple[str, Definition | None]


class DocBlock(TypedDict):
    """One example in a docstring: the API page that shows it, the object it documents, and where its code is."""

    kind: str
    page: str
    file: str
    object: str
    source: str
    line: int
    lang: str
    code: str


class _Documented(TypedDict):
    object: str
    members: list[str]


@dataclass
class Source:
    """A DSPy checkout at its tag, its modules parsed as they are first asked for."""

    repo: Path
    _modules: dict[str, ast.Module | None] = field(default_factory=dict[str, ast.Module | None])

    def blocks(self) -> tuple[list[DocBlock], list[tuple[str, str]]]:
        """Each example in the docstrings of each object an API page renders, and each object no module defines."""
        records: list[DocBlock] = []
        unresolved: list[tuple[str, str]] = []
        docs = self.repo / "docs/docs"

        for path in sorted((docs / "api").rglob("*.md")):
            relative = str(path.relative_to(self.repo))
            page = "/current/" + re.sub(r"(^|/)index$", "", str(path.relative_to(docs)).removesuffix(".md")) + "/"

            for documented in _documented(path):
                targets = self._targets(documented, relative, unresolved)

                records.extend(self._examples(targets, page, relative))

        return records, unresolved

    def _targets(
        self,
        documented: _Documented,
        relative: str,
        unresolved: list[tuple[str, str]],
    ) -> list[tuple[str, Found]]:
        name = documented["object"]
        root = self._dotted(name)

        if root is None:
            unresolved.append((relative, name))
            return []

        targets: list[tuple[str, Found]] = [(name, root)]

        if isinstance(root[1], ast.ClassDef):
            init = self._member(root, "__init__")

            if init:
                targets.append((name + ".__init__", init))

            for member in documented["members"]:
                found = self._member(root, member)

                if found:
                    targets.append((name + "." + member, found))
                else:
                    unresolved.append((relative, name + "." + member))
        elif root[1] is None and documented["members"]:
            for member in documented["members"]:
                resolved = self._resolve(root[0], member)

                if resolved:
                    targets.append((name + "." + member, resolved))

        return targets

    def _examples(self, targets: list[tuple[str, Found]], page: str, relative: str) -> Iterator[DocBlock]:
        for label, (module, node) in targets:
            if node is None:
                continue

            doc = ast.get_docstring(node, clean=False)
            path = self._path(module)

            if not doc or path is None:
                continue

            # The docstring is the body's first statement, whose first line holds the opening quotes.
            first = node.body[0].lineno
            source = str(path.relative_to(self.repo))

            for offset, lang, code in _doc_examples(doc):
                yield DocBlock(
                    kind="docstring",
                    page=page,
                    file=relative,
                    object=label,
                    source=source,
                    line=first + offset,
                    lang=lang,
                    code=code,
                )

    def _exists(self, path: Path) -> bool:
        # macOS folders ignore case: dspy/teleprompt/gepa would otherwise answer for dspy.teleprompt.GEPA.
        named = path.exists() and path.name in {child.name for child in path.parent.iterdir()}

        return named and (path.parent == self.repo or self._exists(path.parent))

    def _path(self, dotted: str) -> Path | None:
        base = self.repo / dotted.replace(".", "/")

        if self._exists(base / "__init__.py"):
            return base / "__init__.py"

        if self._exists(base.with_suffix(".py")):
            return base.with_suffix(".py")

        return None

    def _parsed(self, dotted: str) -> ast.Module | None:
        if dotted not in self._modules:
            path = self._path(dotted)

            self._modules[dotted] = ast.parse(path.read_text()) if path else None

        return self._modules[dotted]

    def _resolve(self, module: str, name: str, depth: int = 0) -> Found | None:
        """Find what defines `name` as seen from `module`."""
        tree = self._parsed(module)
        path = self._path(module)

        if depth > DEPTH or tree is None or path is None:
            return None

        for node in tree.body:
            if isinstance(node, ast.ClassDef | ast.FunctionDef | ast.AsyncFunctionDef) and node.name == name:
                return module, node

            if isinstance(node, ast.Assign):
                for target in node.targets:
                    if isinstance(target, ast.Name) and target.id == name and isinstance(node.value, ast.Name):
                        return self._resolve(module, node.value.id, depth + 1)

        imported = self._imported(tree, module, name, depth, package=path.name == "__init__.py")

        if imported:
            return imported

        # A submodule.
        if self._path(module + "." + name):
            return module + "." + name, None

        return None

    def _imported(self, tree: ast.Module, module: str, name: str, depth: int, *, package: bool) -> Found | None:
        for node in tree.body:
            if not isinstance(node, ast.ImportFrom):
                continue

            for alias in node.names:
                if (alias.asname or alias.name) != name and alias.name != "*":
                    continue

                source = _source(node, module, package=package)
                target = alias.name if alias.name != "*" else name

                # A relative import of a submodule, by its own name.
                if node.module is None and node.level and alias.name != "*" and self._path(source + "." + alias.name):
                    return source + "." + alias.name, None

                resolved = self._resolve(source, target, depth + 1)

                if resolved:
                    return resolved

        return None

    def _dotted(self, dotted: str) -> Found | None:
        parts = ALIASES.get(dotted, dotted).split(".")

        # The longest prefix that is a module, then each name after it.
        for length in range(len(parts), 0, -1):
            module = ".".join(parts[:length])

            if self._path(module):
                current: Found | None = (module, None)

                for name in parts[length:]:
                    if current is None:
                        return None

                    current = self._resolve(current[0], name) if current[1] is None else self._member(current, name)

                return current

        return None

    def _member(self, owner: Found, name: str, seen: set[tuple[str, str]] | None = None) -> Found | None:
        module, cls = owner
        seen = seen or set()

        if not isinstance(cls, ast.ClassDef) or (module, cls.name) in seen:
            return None

        seen.add((module, cls.name))

        for node in cls.body:
            if isinstance(node, ast.FunctionDef | ast.AsyncFunctionDef | ast.ClassDef) and node.name == name:
                return module, node

        for base in cls.bases:
            base_name = (
                base.id if isinstance(base, ast.Name) else (base.attr if isinstance(base, ast.Attribute) else None)
            )
            resolved = self._resolve(module, base_name) if base_name else None

            if resolved and isinstance(resolved[1], ast.ClassDef):
                found = self._member(resolved, name, seen)

                if found:
                    return found

        return None


def _source(node: ast.ImportFrom, module: str, *, package: bool) -> str:
    if not node.level:
        return node.module or ""

    parts = module.split(".")
    base = parts if package else parts[:-1]
    base = base[: len(base) - (node.level - 1)] if node.level > 1 else base

    return ".".join(base + ([node.module] if node.module else []))


def _doc_examples(doc: str) -> Iterator[tuple[int, str, str]]:
    # Each fenced block, dedented, and each run of doctest lines, by the line of the docstring it starts on.
    lines = doc.split("\n")
    at = 0

    while at < len(lines):
        fenced = FENCE.match(lines[at])

        if fenced:
            start = at
            body: list[str] = []
            at += 1

            while at < len(lines) and not CLOSING.match(lines[at]):
                body.append(lines[at])
                at += 1

            yield start, (fenced.group(1) or "").lower(), textwrap.dedent("\n".join(body))
            at += 1
        elif lines[at].strip().startswith(">>>"):
            start = at
            body = []

            while at < len(lines) and lines[at].strip():
                body.append(lines[at].strip())
                at += 1

            yield start, "doctest", "\n".join(body)
        else:
            at += 1


def _documented(path: Path) -> list[_Documented]:
    # Each `::: dotted.name` a page renders, and the members its options list.
    found: list[_Documented] = []
    current: _Documented | None = None
    listing = False

    for line in path.read_text().split("\n"):
        heading = re.match(r"^::: (\S+)", line)

        if heading:
            current = _Documented(object=heading.group(1), members=[])

            found.append(current)
            listing = False

            continue

        if current is None:
            continue

        if re.match(r"^\s+members:\s*$", line):
            listing = True

            continue

        member = re.match(r"^\s+- (\S+)\s*$", line)

        if listing and member:
            current["members"].append(member.group(1))
        elif listing and re.match(r"^\s+\w+:", line):
            listing = False

    return found
