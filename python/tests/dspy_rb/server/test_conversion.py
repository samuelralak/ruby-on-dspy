"""Every rule for a value crossing the wire, checked on its own: outputs to JSON, Examples into DSPy's."""

import re

import dspy
import pydantic
import pytest

from dspy_rb.server import conversion
from dspy_rb.wire.shapes import Example, Score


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
        ([object()], "output answer[0] is an object, which JSON cannot carry"),
        ({object(): "x"}, "output answer has a key that is an object, which JSON cannot carry"),
        ({"x": {1: "a secret", "1": "another"}}, "output answer.x has two keys JSON writes as 1"),
    ],
)
def test_an_output_json_cannot_carry_fails_naming_where(value: object, where: str) -> None:
    """An output JSON cannot carry raises, naming where in it, never the value."""
    with pytest.raises(ValueError, match=f"^{re.escape(where)}$"):
        conversion.outputs(dspy.Prediction(answer=value))


def test_an_example_is_dspys_own_its_record_as_its_base_and_its_input_keys_set() -> None:
    """A wire Example becomes DSPy's, a field named base kept a field, its input keys set only when given."""
    built = conversion.example(
        Example(record={"base": "x", "question": "?", "dspy_uuid": "u"}, input_keys=["question"]),
    )
    plain = conversion.example(Example(record={"answer": "4"}))

    assert built == dspy.Example({"base": "x", "question": "?", "dspy_uuid": "u"})
    assert built.keys(include_dspy=True) == ["base", "question", "dspy_uuid"]
    assert built.inputs().keys() == ["question"]

    with pytest.raises(ValueError, match="Inputs have not been set"):
        plain.inputs()


def test_a_dspy_example_crosses_with_every_field_in_order_and_its_input_keys_sorted() -> None:
    """DSPy's Example crosses back with its dspy_ fields, its values as JSON, and its set of input keys sorted."""
    example = dspy.Example(question="?", tags={"b", "a"}, dspy_uuid="u").with_inputs("tags", "question")

    assert conversion.wire_example(example) == Example(
        record={"question": "?", "tags": ["a", "b"], "dspy_uuid": "u"},
        input_keys=["question", "tags"],
    )
    assert conversion.wire_example(dspy.Example(answer="4")) == Example(record={"answer": "4"})


def test_a_score_crosses_as_a_value_or_a_predictions_fields() -> None:
    """A metric's value crosses as it is; a Prediction, as DSPy's metrics give, as its fields."""
    assert conversion.score(1) == Score(value=1)
    assert conversion.score(dspy.Prediction(score=0.5, feedback="half")) == Score(
        prediction={"score": 0.5, "feedback": "half"},
    )

    with pytest.raises(ValueError, match=r"^score is a bytes, which JSON cannot carry$"):
        conversion.score(b"raw")
