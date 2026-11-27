"""Every rule for a value crossing the wire, checked on its own: outputs to JSON."""

import re

import dspy
import pydantic
import pytest

from dspy_rb.server import conversion


class _Point(pydantic.BaseModel):
    x: int
    tags: tuple[str, ...]


def test_outputs_give_each_field_as_json_and_a_reasoning_as_its_text() -> None:
    """Outputs come as JSON values, a Reasoning as its text."""
    prediction = dspy.Prediction(answer="Paris", reasoning=dspy.Reasoning(content="It is the capital."), score=0.9)

    assert conversion.outputs(prediction) == {"answer": "Paris", "reasoning": "It is the capital.", "score": 0.9}


def test_a_pydantic_value_crosses_as_its_json_dump_and_a_tuple_as_a_list() -> None:
    """A pydantic value crosses as its JSON dump, a tuple as a list, and keys as JSON writes them."""
    prediction = dspy.Prediction(point=_Point(x=1, tags=("a", "b")), pair=(1, None), counts={1: "one", None: "none"})

    assert conversion.outputs(prediction) == {
        "point": {"x": 1, "tags": ["a", "b"]},
        "pair": [1, None],
        "counts": {"1": "one", "null": "none"},
    }


def test_a_set_crosses_sorted_and_one_whose_items_have_no_order_sorted_by_their_json() -> None:
    """A set becomes a sorted list, by each item's JSON text when its items cannot be ordered."""
    prediction = dspy.Prediction(titles={"b", "c", "a"}, mixed=frozenset({2, "1", (0, 1), None}))

    assert conversion.outputs(prediction) == {"titles": ["a", "b", "c"], "mixed": ["1", 2, [0, 1], None]}


@pytest.mark.parametrize(
    ("value", "where"),
    [
        (float("nan"), "output answer is nan, which JSON cannot carry"),
        ([1, {"at": b"raw"}], "output answer[1].at is a bytes, which JSON cannot carry"),
        ({(1, 2): "pair"}, "output answer has a key that is a tuple, which JSON cannot carry"),
    ],
)
def test_an_output_json_cannot_carry_fails_naming_where(value: object, where: str) -> None:
    """An output JSON cannot carry raises, naming where in it, never the value."""
    with pytest.raises(ValueError, match=f"^{re.escape(where)}$"):
        conversion.outputs(dspy.Prediction(answer=value))
