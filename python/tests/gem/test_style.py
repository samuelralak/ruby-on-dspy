"""Empty lines between steps, one-line comments, and no hand-written __init__: rules ruff cannot check."""

import ast
import io
import itertools
import tokenize
from pathlib import Path
from typing import Final

import pytest

ROOT = Path(__file__).resolve().parents[2]
CHECKED = sorted(path for folder in ("dspy_rb", "tests") for path in (ROOT / folder).rglob("*.py"))

SUPPORT = ROOT / "tests" / "support"

# Host code, left as it is until the host redesign replaces it.
HOSTS = [
    ROOT / "dspy_rb" / "server" / "calls.py",
    ROOT / "dspy_rb" / "server" / "slots.py",
    ROOT / "tests" / "dspy_rb" / "server" / "test_slots.py",
    *(SUPPORT / name for name in ("fresh.py", "guarding_host.py", "stopping_host.py", "unreadable_host.py")),
]
BUILT = sorted([*(ROOT / "dspy_rb").rglob("*.py"), *(path for path in SUPPORT.rglob("*.py") if path not in HOSTS)])
BLOCKS = (ast.If, ast.For, ast.AsyncFor, ast.While, ast.With, ast.AsyncWith, ast.Try, ast.TryStar, ast.Match)
BEFORE = "add an empty line before this block statement"
AFTER = "add an empty line after this block statement"
ASSIGNED = "add an empty line after these assignments"
COMMENTED = "add an empty line above this statement's comment"
LONG = "keep a comment to one short line"


def offenses(source: str) -> list[tuple[int, str]]:
    """Each missing empty line: the line it goes after, and the offense on the line it names."""
    lines = source.splitlines()
    found: list[tuple[int, str]] = []

    for node in ast.walk(ast.parse(source)):
        for body in _bodies(node):
            for first, second in itertools.pairwise(body):
                end = first.end_lineno or first.lineno

                if _start(second, lines) - end != 1:
                    continue

                if isinstance(second, BLOCKS):
                    found.append((end, f"line {second.lineno}: {BEFORE}"))
                elif isinstance(first, BLOCKS):
                    found.append((end, f"line {end}: {AFTER}"))
                elif _start(second, lines) < _first(second):
                    found.append((end, f"line {_start(second, lines)}: {COMMENTED}"))
                elif _assignment(first) and not _assignment(second):
                    found.append((end, f"line {first.lineno}: {ASSIGNED}"))

    return sorted(found)


def _bodies(node: ast.AST) -> list[list[ast.stmt]]:
    if isinstance(node, ast.Module | ast.ClassDef | ast.FunctionDef | ast.AsyncFunctionDef) and ast.get_docstring(node):
        # A docstring is no step, and ruff's D202 wants none after it.
        return [node.body[1:]]

    match node:
        case ast.If() | ast.For() | ast.AsyncFor() | ast.While():
            return [node.body, node.orelse]
        case ast.Try() | ast.TryStar():
            return [node.body, node.orelse, node.finalbody]
        case (
            ast.Module()
            | ast.ClassDef()
            | ast.FunctionDef()
            | ast.AsyncFunctionDef()
            | ast.With()
            | ast.AsyncWith()
            | ast.ExceptHandler()
            | ast.match_case()
        ):
            return [node.body]
        case _:
            return []


# A comment directly above a statement goes with it, so the empty line goes above the comment.
def _start(statement: ast.stmt, lines: list[str]) -> int:
    line = _first(statement)

    while line > 1 and lines[line - 2].strip().startswith("#"):
        line -= 1

    return line


def _first(statement: ast.stmt) -> int:
    decorators = statement.decorator_list if isinstance(statement, ast.FunctionDef | ast.ClassDef) else []

    return min([statement.lineno, *(decorator.lineno for decorator in decorators)])


def _assignment(statement: ast.stmt) -> bool:
    match statement:
        case ast.Assign(targets=targets):
            return all(_local(target) for target in targets)
        case ast.AnnAssign(target=target) | ast.AugAssign(target=target):
            return _local(target)
        case _:
            return False


def _local(target: ast.expr) -> bool:
    match target:
        case ast.Name():
            return True
        case ast.Tuple(elts=items) | ast.List(elts=items):
            return all(_local(item) for item in items)
        case ast.Starred(value=value):
            return _local(value)
        case _:
            return False


def hand_written_inits(source: str, *, programs: bool = False) -> list[str]:
    """Each __init__ written outside an exception class, or a DSPy program where `programs` allows one."""
    found: list[str] = []

    for node in ast.walk(ast.parse(source)):
        if isinstance(node, ast.ClassDef) and not _exempt(node, programs=programs):
            inits = [item for item in node.body if isinstance(item, ast.FunctionDef) and item.name == "__init__"]

            found.extend(f"line {init.lineno}: {node.name} writes __init__" for init in inits)

    return found


# An exception takes its message as it is made; a test's DSPy program makes its predictors there, as DSPy's docs do.
def _exempt(node: ast.ClassDef, *, programs: bool) -> bool:
    names = [
        base.id if isinstance(base, ast.Name) else base.attr
        for base in node.bases
        if isinstance(base, ast.Name | ast.Attribute)
    ]
    program = programs and any(ast.unparse(base) == "dspy.Module" for base in node.bases)

    return program or any(name.endswith(("Error", "Exception")) for name in names)


CASES: list[tuple[str, list[str]]] = [
    ("def f():\n    prepare()\n    if ready:\n        go()\n    finish()\n", [BEFORE, AFTER]),
    ("def f():\n    first = 1\n    second, third = pair\n    use(first, second, third)\n", [ASSIGNED]),
    ("def f():\n    prepare()\n    # Why it waits.\n    with lock:\n        work()\n", [BEFORE]),
    ("def f():\n    for item in items:\n        item()\n\n    value = 1\n    self.value = value\n", [ASSIGNED]),
    ("def f():\n    if ready:\n        go()\n\n    value = items[0]\n    count = len(items)\n", []),
    ("def f():\n    try:\n        go()\n    except Error:\n        stop()\n        raise\n", []),
    ('def f():\n    """Go."""\n    if ready:\n        go()\n', []),
    ("class C:\n    a: int = 0\n    b: int = 1\n    # Why.\n    c: int = 2\n    d: int = 3\n", [COMMENTED]),
    ("A = 1\n# Why.\nB = 2\n", [COMMENTED]),
    ("def f():\n    first = 1\n    # Why.\n    use(first)\n", [COMMENTED]),
    ("# Why both.\nA = 1\nB = 2\n\n\ndef f():\n    # Why.\n    go()\n", []),
]


@pytest.mark.parametrize(("source", "expected"), CASES)
def test_the_check_finds_each_missing_empty_line(source: str, expected: list[str]) -> None:
    assert [problem.split(": ", 1)[1] for _, problem in offenses(source)] == expected


@pytest.mark.parametrize("path", CHECKED, ids=lambda path: str(path.relative_to(ROOT)))
def test_every_body_separates_its_steps(path: Path) -> None:
    assert [problem for _, problem in offenses(path.read_text())] == []


PROGRAM: Final = "class Program(dspy.Module):\n    def __init__(self):\n        self.answer = dspy.Predict('q -> a')\n"
INITS: list[tuple[str, bool, list[str]]] = [
    ("class Plain:\n    def __init__(self):\n        self.x = 1\n", False, ["line 2: Plain writes __init__"]),
    ("class Refused(ValueError):\n    def __init__(self, reason):\n        super().__init__(reason)\n", False, []),
    ("@dataclass\nclass Value:\n    x: int = 0\n", False, []),
    (PROGRAM, True, []),
    (PROGRAM, False, ["line 2: Program writes __init__"]),
]


@pytest.mark.parametrize(("source", "programs", "expected"), INITS)
def test_the_check_finds_each_hand_written_init(source: str, *, programs: bool, expected: list[str]) -> None:
    assert hand_written_inits(source, programs=programs) == expected


@pytest.mark.parametrize("path", BUILT, ids=lambda path: str(path.relative_to(ROOT)))
def test_no_class_writes_its_own_init(path: Path) -> None:
    assert hand_written_inits(path.read_text(), programs=path.is_relative_to(SUPPORT)) == []


def long_comments(source: str) -> list[str]:
    """Each comment line under another, and each module's or class's docstring over one line."""
    tokens = tokenize.generate_tokens(io.StringIO(source).readline)
    own = [each.start[0] for each in tokens if each.type == tokenize.COMMENT and each.line.lstrip().startswith("#")]
    under = [line for above, line in itertools.pairwise(own) if line == above + 1]
    docs = [
        node for node in ast.walk(ast.parse(source)) if isinstance(node, ast.Module | ast.ClassDef) and not _told(node)
    ]
    long = [node.body[0].lineno for node in docs if "\n" in (ast.get_docstring(node) or "")]

    return [f"line {line}: {LONG}" for line in [*under, *long]]


# A Signature's docstring is no comment: it is the instructions DSPy sends.
def _told(node: ast.Module | ast.ClassDef) -> bool:
    return isinstance(node, ast.ClassDef) and any(ast.unparse(base) == "dspy.Signature" for base in node.bases)


SIGNATURE: Final = 'class Answer(dspy.Signature):\n    """Answer.\n    - be brief"""\n'
COMMENTS: list[tuple[str, list[str]]] = [
    ("# Why it waits,\n# and more.\nwait()\n", [f"line 2: {LONG}"]),
    ('"""A module.\n\nAnd more."""\n', [f"line 1: {LONG}"]),
    ('class C:\n    """A class.\n\n    And more."""\n', [f"line 2: {LONG}"]),
    ("# Why it waits.\nwait()  # until ready\n# Why it goes.\ngo()\n", []),
    ('TEXT = """\n# not a comment\n# nor this\n"""\n', []),
    (SIGNATURE, []),
]


@pytest.mark.parametrize(("source", "expected"), COMMENTS)
def test_the_check_finds_each_long_comment(source: str, expected: list[str]) -> None:
    assert long_comments(source) == expected


@pytest.mark.parametrize(
    "path",
    [path for path in CHECKED if path not in HOSTS],
    ids=lambda path: str(path.relative_to(ROOT)),
)
def test_every_comment_is_one_line(path: Path) -> None:
    assert long_comments(path.read_text()) == []
