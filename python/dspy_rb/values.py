"""The Python side's values: data, immutable, beside the wire's generated views."""

from dataclasses import dataclass
from typing import TypedDict, override

from dspy_rb.wire.shapes import Refused


class CacheOptions(TypedDict, total=False):
    """The keywords for `dspy.configure_cache` that Ruby's DSPyRb.config.cache takes, given ones only."""

    enable_disk_cache: bool
    enable_memory_cache: bool
    disk_cache_dir: str
    disk_size_limit_bytes: int
    memory_max_entries: int


@dataclass(frozen=True, kw_only=True)
class Spawning:
    """A spawned server's settings, as Ruby passes them: its threads, whether DSPy logs, and its cache when given."""

    threads: int
    logging: bool
    cache: CacheOptions | None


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
