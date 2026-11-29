"""Every code block in DSPy's docs pages and the notebooks they link, read as text and never run."""

import json
import re
from collections.abc import Iterator
from pathlib import Path
from typing import Final, NotRequired, TypedDict, cast

FENCE: Final = re.compile(r"^(\s*)(`{3,}|~{3,})\s*\{?\s*\.?([A-Za-z0-9_+\-]*)([^`]*)$")
CELL: Final = re.compile(r'^\s*"cell_type": "(code|markdown|raw)",?\s*$')

# Only !, % and comments: a notebook cell that runs shell commands.
MAGIC: Final = ("!", "%")


class Block(TypedDict):
    """One code block: where it is, its language, and its code."""

    line: int
    lang: str
    info: str
    code: str
    kind: str
    file: str
    page: str
    indent: NotRequired[int]
    cell: NotRequired[int]
    output: NotRequired[str]
    has_output: NotRequired[bool]


class _Output(TypedDict, total=False):
    text: list[str] | str
    data: dict[str, list[str] | str]
    output_type: str
    ename: str
    evalue: str


class _Cell(TypedDict):
    cell_type: str
    source: list[str] | str
    outputs: NotRequired[list[_Output]]


def read(docs: Path, notebooks: list[Path]) -> list[Block]:
    """Read each page under `docs` (a checkout's docs/docs) in name order, then each linked notebook given."""
    found: list[Block] = []

    for path in sorted(docs.rglob("*")):
        if path.suffix not in {".md", ".ipynb"}:
            continue

        relative = str(path.relative_to(docs))
        made = _markdown(path.read_text()) if path.suffix == ".md" else _notebook(path)

        for block in made:
            block["file"] = "docs/docs/" + relative
            block["page"] = _page_of(relative)
            found.append(block)

    for path in notebooks:
        for block in _notebook(path):
            block["file"] = f"linked:{path.parent.name}/{path.name}"
            block["page"] = "linked:" + path.parent.name
            found.append(block)

    return found


def _page_of(relative: str) -> str:
    page = re.sub(r"\.(md|ipynb)$", "", relative)
    page = re.sub(r"(^|/)index$", "", page)

    return "/current/" + (page + "/" if page else "")


def _markdown(text: str) -> Iterator[Block]:
    lines = text.split("\n")
    at = 0

    while at < len(lines):
        opened = FENCE.match(lines[at])

        if not opened:
            at += 1

            continue

        indent, fence, lang, rest = opened.groups()

        # The fence's own line, counted from one.
        start = at + 1
        body: list[str] = []
        at += 1
        closing = re.compile(r"^(\s*)" + re.escape(fence[0]) + "{" + str(len(fence)) + r",}\s*$")

        while at < len(lines) and not closing.match(lines[at]):
            line = lines[at]

            body.append(line[len(indent) :] if line.startswith(indent) else line.lstrip())
            at += 1

        code = "\n".join(body)

        yield Block(
            line=start,
            lang=(lang or "").lower(),
            info=rest.strip(),
            indent=len(indent),
            code=code,
            kind="md-fence",
            file="",
            page="",
        )
        at += 1


def _notebook(path: Path) -> Iterator[Block]:
    raw = path.read_text()
    cells = cast("list[_Cell]", json.loads(raw)["cells"])
    starts = [number for number, line in enumerate(raw.split("\n"), 1) if CELL.match(line)]

    for index, cell in enumerate(cells):
        source = "".join(cell["source"]) if isinstance(cell["source"], list) else cell["source"]
        line = starts[index] if index < len(starts) else 0

        if cell["cell_type"] == "code":
            yield Block(
                line=line,
                cell=index,
                lang="shell-magic" if _magic(source) else "python",
                info="",
                code=source,
                output=_shown(cell)[:4000],
                has_output=bool(cell.get("outputs")),
                kind="nb-cell",
                file="",
                page="",
            )
        elif cell["cell_type"] == "markdown":
            for block in _markdown(source):
                block["cell"] = index
                block["line"] = line
                block["kind"] = "nb-md-fence"

                yield block


def _magic(source: str) -> bool:
    lines = source.split("\n")

    return source.lstrip().startswith(MAGIC) and all(
        line.strip().startswith((*MAGIC, "#")) or not line.strip() for line in lines
    )


def _shown(cell: _Cell) -> str:
    texts: list[str] = []

    for output in cell.get("outputs", []):
        if "text" in output:
            texts.append("".join(output["text"]))
        elif "data" in output and "text/plain" in output["data"]:
            texts.append("".join(output["data"]["text/plain"]))
        elif output.get("output_type") == "error":
            texts.append("ERROR " + output.get("ename", "") + ": " + output.get("evalue", ""))

    return "\n".join(texts)
