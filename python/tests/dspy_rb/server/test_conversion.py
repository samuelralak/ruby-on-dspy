"""Every rule for a value crossing the wire, checked on its own: outputs to JSON, Examples into DSPy's."""

import json
import re
from typing import Any, cast

import dspy
import pydantic
import pytest
from dspy.experimental import Choice, Noul, Score
from dspy.lm15 import CacheConfig
from dspy.utils.dummies import DummyLM

from dspy_rb.server import conversion
from dspy_rb.wire.lines import RefusedError
from dspy_rb.wire.shapes import (
    CallInput,
    CustomType,
    Ended,
    Example,
    Field,
    JsonValue,
    MetricScore,
    RecordField,
    ToolArg,
    Typed,
)


class _Point(pydantic.BaseModel):
    x: int
    tags: tuple[str, ...]


def test_outputs_give_each_field_as_json_and_a_reasoning_as_its_text() -> None:
    prediction = dspy.Prediction(answer="Paris", reasoning=dspy.Reasoning(content="It is the capital."), score=0.9)

    assert conversion.outputs(prediction) == {"answer": "Paris", "reasoning": "It is the capital.", "score": 0.9}


def test_a_pydantic_value_crosses_as_its_json_dump_and_a_tuple_as_a_list() -> None:
    prediction = dspy.Prediction(point=_Point(x=1, tags=("a", "b")), pair=(1, None), counts={1: "one", None: "none"})

    assert conversion.outputs(prediction) == {
        "point": {"x": 1, "tags": ["a", "b"]},
        "pair": [1, None],
        "counts": {"1": "one", "null": "none"},
    }


def test_a_set_crosses_sorted_and_one_whose_items_have_no_order_sorted_by_their_json() -> None:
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
    with pytest.raises(ValueError, match=f"^{re.escape(where)}$"):
        conversion.outputs(dspy.Prediction(answer=value))


def test_a_prompt_cache_crosses_as_the_fields_set_as_dspy_saves_one() -> None:
    assert conversion.value(CacheConfig(prefix="stable"), "kwargs") == {"mode": "auto", "prefix": "stable"}


def test_an_example_is_dspys_own_its_record_as_its_base_and_its_input_keys_set() -> None:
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
    example = dspy.Example(question="?", tags={"b", "a"}, dspy_uuid="u").with_inputs("tags", "question")

    assert conversion.wire_example(example) == Example(
        record={"question": "?", "tags": ["a", "b"], "dspy_uuid": "u"},
        input_keys=["question", "tags"],
    )
    assert conversion.wire_example(dspy.Example(answer="4")) == Example(record={"answer": "4"})


def test_a_demo_dspy_loads_from_a_file_is_a_dict_and_crosses_with_no_input_keys() -> None:
    demo: dict[str, object] = {"question": "?", "tags": {"b", "a"}}

    assert conversion.wire_example(demo) == Example(record={"question": "?", "tags": ["a", "b"]})


def test_a_score_crosses_as_a_value_or_a_predictions_fields() -> None:
    assert conversion.score(1) == MetricScore(value=1)
    assert conversion.score(dspy.Prediction(score=0.5, feedback="half")) == MetricScore(
        prediction={"score": 0.5, "feedback": "half"},
    )

    with pytest.raises(ValueError, match=r"^score is a bytes, which JSON cannot carry$"):
        conversion.score(b"raw")


def test_a_prediction_among_values_crosses_as_its_fields_where_typed_names_it() -> None:
    prediction = dspy.Prediction(found=[dspy.Prediction(note="a shelf", dspy_uuid="u")])

    assert conversion.outputs(prediction) == {"found": [{"note": "a shelf", "dspy_uuid": "u"}]}
    assert conversion.typed(prediction) == [Typed(path=["found", 0], type="Prediction")]


def test_a_refill_puts_each_value_in_every_list_or_dict_holding_it_their_items_shared_one_that_fails_left() -> None:
    steps: list[object] = ["sent"]
    again: list[object] = ["sent"]
    notes: dict[str, object] = {"seen": []}
    kept: list[object] = ["sent"]
    holders = [CallInput(request=9, name="x"), CallInput(request=5, name="steps"), CallInput(request=6, name="steps")]
    missing = [Typed(path=["value", 3], type="History")]
    ended = [
        Ended(inputs=holders, value=[{"said": "a"}, "r"], typed=[Typed(path=["value", 1], type="Reasoning")]),
        Ended(inputs=[CallInput(request=5, name="notes")], value={"seen": ["one"]}),
        Ended(inputs=[CallInput(request=5, name="kept")], value=["x"], typed=missing),
    ]

    conversion.refill({5: {"steps": steps, "notes": notes, "kept": kept}, 6: {"steps": again}}, ended)

    assert steps == again == [{"said": "a"}, dspy.Reasoning(content="r")]
    assert steps[0] is again[0]
    assert (notes, kept) == ({"seen": ["one"]}, ["sent"])


def search(query: str) -> str:
    """Search the docs."""
    return f"result for {query}"


def shelf() -> dspy.Image:
    """Look at the shelf."""
    return dspy.Image("https://example.com/shelf.png")


def test_a_react_history_crosses_its_media_as_fields_inside_first_and_is_held_as_dspys_own_again() -> None:
    react = dspy.ReAct("photo: dspy.Image -> answer", tools=[shelf])
    photo = dspy.Image("https://example.com/mug.png")
    turns: list[dict[str, object]] = [
        {"next_thought": "Look.", "tool_calls": {"tool_calls": [{"name": name, "args": args}]}}
        for name, args in [("shelf", {}), ("submit", {"answer": "A mug."})]
    ]

    with dspy.context(lm=DummyLM(turns)):
        history = react(photo=photo).history

    prediction = dspy.Prediction(photo=photo, history=history)
    crossed = json.loads(json.dumps(conversion.outputs(prediction)))
    typed = conversion.typed(prediction) or []
    given = cast("dict[str, object]", conversion.retyped(crossed, typed))

    assert "CUSTOM-TYPE" not in json.dumps(crossed)
    assert [each.type for each in typed] == [
        "Image",
        "Image",
        "Reasoning",
        "Image",
        "ToolCalls",
        "Reasoning",
        "ToolCalls",
        "History",
    ]
    assert given == dict(prediction.items())
    assert conversion.retyped({"url": photo.url}, [Typed(path=[], type="Image")]) == photo


def test_a_react_demo_dspy_bootstraps_crosses_intact_its_prompt_dspys_own_under_the_chat_and_json_adapters() -> None:
    react = dspy.ReAct("question -> answer", tools=[search], max_iters=2)
    look: dict[str, object] = {
        "next_thought": "Look.",
        "tool_calls": {"tool_calls": [{"name": "search", "args": {"query": "x"}}]},
    }
    done: dict[str, object] = {
        "next_thought": "Done.",
        "tool_calls": {"tool_calls": [{"name": "submit", "args": {"answer": "Paris"}}]},
    }
    trainset = [dspy.Example(question="?", answer="Paris").with_inputs("question")]

    with dspy.context(lm=DummyLM([look, done], adapter=dspy.JSONAdapter()), adapter=dspy.JSONAdapter()):
        leaf = dspy.BootstrapFewShot(max_labeled_demos=0).compile(react, trainset=trainset).named_predictors()[0][1]

    demo = cast("dspy.Example", leaf.demos[0])
    crossed = conversion.example(conversion.wire_example(demo))
    inputs: dict[str, object] = {name: getattr(demo, name) for name in ["question", "history", "tools", "turn_budget"]}

    for adapter in [dspy.JSONAdapter(), dspy.ChatAdapter()]:
        assert adapter.format(leaf.signature, [crossed], inputs) == adapter.format(leaf.signature, [demo], inputs)


def test_a_decision_is_named_by_its_kind_and_made_again_as_its_input_fields_declared_class() -> None:
    urgent: type[Noul] = cast("Any", Noul)[(True, "Blocked"), (False, "Usable")]
    level: type[Score] = cast("Any", Score)["Minor", "Major"]
    pick: type[Choice] = cast("Any", Choice)[("bug", None),]
    prediction = dspy.Prediction(
        urgent=urgent.model_validate({"confidence": 0.4, "value": True, "probability": 0.7}),
        level=level.model_validate({"confidence": 0.5, "value": 0.8, "probabilities": {0: 0.2, 1: 0.8}}),
        pick=pick.model_validate({"confidence": 0.6, "value": "bug"}),
    )
    crossed = cast(
        "dict[str, object]",
        conversion.retyped(conversion.outputs(prediction), conversion.typed(prediction)),
    )
    fields = dspy.make_signature("ticket, urgent: Urgent -> page", custom_types={"Urgent": urgent}).fields
    given = conversion.declared({**crossed, "ticket": "x"}, fields)

    assert [(type(each), cast("pydantic.BaseModel", each).model_dump()) for each in crossed.values()] == [
        (kind, cast("pydantic.BaseModel", each).model_dump())
        for kind, (_, each) in zip([Noul, Score, Choice], prediction.items(), strict=True)
    ]
    assert [type(given["urgent"]), type(given["level"]), given["ticket"]] == [urgent, Score, "x"]


def test_a_decision_its_input_fields_class_refuses_goes_as_given_as_dspy_by_hand_sends_it() -> None:
    pick: type[Choice] = cast("Any", Choice)[("x", "X"), ("y", "Y")]
    level: type[Score] = cast("Any", Score)["Low", "High"]
    fields = dspy.make_signature("pick: Pick, level: Level -> page", custom_types={"Pick": pick, "Level": level}).fields
    given: dict[str, object] = {
        "pick": Choice.model_validate({"confidence": 0.5, "value": "billing"}),
        "level": Score.model_validate({"confidence": 0.5, "value": 2.5}),
    }

    assert conversion.declared(given, fields) == given


def test_a_type_in_the_gems_words_passes_with_the_declared_types_it_names() -> None:
    urgent = "Decision_" + "a" * 64
    declared = {urgent: CustomType(kind="Noul", options=[])}
    dspy_types = ["dspy.History", "dspy.Image", "dspy.Audio", "dspy.File", "dspy.experimental.Noul"]

    for each in ["str", "int", "float", "bool", *dspy_types, f"Optional[dict[str, list[{urgent}]]]"]:
        conversion.refuse_unwritten(Field(name="answer", role="output", type=each, custom_types=declared))
        conversion.refuse_unwritten(ToolArg(name="key", type=each, required=True, custom_types=declared))


@pytest.mark.parametrize(
    ("declared", "named"),
    [
        (Field(name="answer", role="output", type="list[not_a_gem_type]"), "the field answer"),
        (Field(name="answer", role="output", type="dict[str, strint]"), "the field answer"),
        (Field(name="answer", role="output", type="Decision_" + "a" * 64), "the field answer"),
        (ToolArg(name="key", type="Optional[not_a_gem_type]", required=True), "the argument key"),
    ],
)
def test_a_type_the_gem_doesnt_write_is_refused_naming_its_field_alone(declared: Field | ToolArg, named: str) -> None:
    with pytest.raises(RefusedError, match=f"^{named} has a name or type ruby-on-dspy doesn't write$"):
        conversion.refuse_unwritten(declared)


# With no docstring, which would be its description: a Ruby record has none.
class Address(pydantic.BaseModel):
    city: str


class Contact(pydantic.BaseModel):
    name: str
    stars: float = 4
    addresses: list[Address]


def test_a_record_ruby_made_dumps_and_shows_as_dspy_by_hand_its_model() -> None:
    fields: dict[str, JsonValue] = {"name": "Ana", "stars": 4.0, "addresses": [{"city": "Austin"}]}
    marks = [
        Typed(path=["c", "addresses", 0], type="Record", ruby="Crm::Address"),
        Typed(path=["c"], type="Record", ruby="Crm::Contact"),
    ]
    held = cast("dict[str, Any]", conversion.retyped({"c": fields}, marks))["c"]
    hand = Contact.model_validate(fields)
    other = conversion.retyped({"name": "Bo"}, [Typed(path=[], type="Record", ruby="Sales::Contact")])

    assert conversion.typed({"s": other}) == [Typed(path=["s"], type="Record", ruby="Sales::Contact")]
    assert (json.dumps(held.model_dump()), repr(held)) == (json.dumps(hand.model_dump()), repr(hand))
    assert conversion.typed({"c": held}) == marks


def test_a_records_field_of_a_type_the_gem_doesnt_write_is_refused_naming_it_alone() -> None:
    stray = CustomType(
        kind="Record",
        ruby="Crm::Stray",
        fields=[RecordField(name="when", type="datetime", required=True)],
    )

    with pytest.raises(RefusedError, match=r"^the field when has a name or type ruby-on-dspy doesn't write$"):
        conversion.declared_types([Field(name="c", role="output", custom_types={"Decision_" + "a" * 64: stray})])


def test_a_record_ruby_made_as_an_input_is_made_its_fields_model_and_a_dict_goes_as_given() -> None:
    name = "Decision_" + "a" * 64
    address = CustomType(
        kind="Record",
        ruby="Crm::Address",
        fields=[RecordField(name="city", type="str", required=True)],
    )
    built = conversion.declared_types([Field(name="a", role="input", custom_types={name: address})])
    fields = dspy.make_signature(f"a: {name}, b: {name} -> answer", custom_types=built).fields
    held = conversion.retyped({"city": "Austin"}, [Typed(path=[], type="Record", ruby="Crm::Address")])
    declared = conversion.declared({"a": held, "b": {"city": "Austin"}}, fields)

    assert (type(declared["a"]), declared["b"]) == (built[name], {"city": "Austin"})
