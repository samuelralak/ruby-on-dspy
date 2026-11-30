"""DSPy's optimizers, by the names the wire gives them."""

from dataclasses import dataclass
from typing import get_args, get_type_hints

from dspy_rb.server import optimization
from dspy_rb.wire.shapes import Compile


def test_the_optimizers_are_the_wires_own_names() -> None:
    taken = get_type_hints(Compile)["optimizer"]
    names = {get_args(get_type_hints(each)["name"])[0] for each in get_args(taken) or (taken,)}

    assert set(optimization.OPTIMIZERS) == names


@dataclass(frozen=True, kw_only=True, slots=True)
class Seeded:
    name: str = "seeded"
    seed: int | None = None
    none: list[str] | None = None


def test_options_set_the_name_aside_and_give_none_for_each_name_none_lists() -> None:
    assert optimization.options(Seeded(seed=3)) == {"seed": 3}
    assert optimization.options(Seeded(none=["seed"])) == {"seed": None}
