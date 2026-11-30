"""DSPy's optimizers, by the names the wire gives them."""

from typing import get_args, get_type_hints

from dspy_rb.server import optimization
from dspy_rb.wire.shapes import LabeledFewShotOptions


def test_the_optimizers_are_the_wires_own_names() -> None:
    assert set(optimization.OPTIMIZERS) == set(get_args(get_type_hints(LabeledFewShotOptions)["name"]))
