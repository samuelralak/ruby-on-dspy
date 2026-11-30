"""DSPy's optimizers, by the names the wire gives them."""

from typing import get_args, get_type_hints

from dspy_rb.server import optimization
from dspy_rb.wire.shapes import Compile


def test_the_optimizers_are_the_wires_own_names() -> None:
    taken = get_type_hints(Compile)["optimizer"]
    names = {get_args(get_type_hints(each)["name"])[0] for each in get_args(taken) or (taken,)}

    assert set(optimization.OPTIMIZERS) == names
