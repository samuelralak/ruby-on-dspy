"""The Python side's values: data, immutable, beside the wire's generated views."""

from dataclasses import dataclass
from typing import override

from dspy_rb.wire.shapes import Refused


@dataclass(frozen=True, kw_only=True)
class Spawning:
    """A spawned server's settings, as Ruby passes them: its threads, and whether DSPy logs."""

    threads: int
    logging: bool


@dataclass(frozen=True)
class Mismatch:
    """Where a value departs from the wire's definition, and how; never the value itself."""

    path: str
    problem: str

    @override
    def __str__(self) -> str:
        return f"{self.path or 'the line'}: {self.problem}"


@dataclass(frozen=True)
class Malformed:
    """A line that is not one the wire defines: `reply` refuses it, under its id when it has one; `kind` it claims."""

    reply: Refused
    kind: str | None = None


@dataclass(frozen=True)
class Wake:
    """A cancel arrived: a thread waiting on Ruby looks at its exchange again."""


@dataclass(frozen=True)
class Gone:
    """The end of Ruby's input: no callback will be answered."""


@dataclass(frozen=True)
class Broken:
    """Ruby's answer to a callback could not be read."""

    reason: str
