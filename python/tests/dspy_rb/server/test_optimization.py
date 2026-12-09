"""DSPy's optimizers, by the names the wire gives them."""

import types
from dataclasses import dataclass
from typing import cast, get_args, get_type_hints

import dspy

from dspy_rb.server import build, optimization
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire.shapes import (
    LM,
    BootstrapFewShotOptions,
    Compile,
    RubyMetric,
    TeacherSettings,
)


def test_the_optimizers_are_the_wires_own_names() -> None:
    taken = get_type_hints(Compile)["optimizer"]
    names = {get_args(get_type_hints(each)["name"])[0] for each in get_args(taken) or (taken,)}

    assert set(optimization.OPTIMIZERS) == names


@dataclass(frozen=True, kw_only=True, slots=True)
class Seeded:
    name: str = "seeded"
    seed: int | None = None
    none: list[str] | None = None


def test_options_set_the_name_aside_and_give_none_for_each_name_none_lists(ruby: Ruby) -> None:
    assert optimization.options(Seeded(seed=3), ruby, 1, {}, lms=build.LMTable()) == {"seed": 3}
    assert optimization.options(Seeded(none=["seed"]), ruby, 1, {}, lms=build.LMTable()) == {"seed": None}


def test_options_are_each_taken_as_dspy_takes_its_kind_a_model_built_anew_for_each_compile(ruby: Ruby) -> None:
    settings = TeacherSettings(lm=LM(model="standin", options={}))
    made = BootstrapFewShotOptions(
        metric=RubyMetric(ruby="exact", parameters=[]),
        teacher_settings=settings,
        max_rounds=2,
    )
    taken = [optimization.options(made, ruby, 1, {}, lms=build.LMTable()) for _ in range(2)]
    lms = [cast("dict[str, object]", each["teacher_settings"])["lm"] for each in taken]
    metric = taken[0]["metric"]

    assert isinstance(metric, types.FunctionType)
    assert (metric.__name__, taken[0]["max_rounds"]) == ("exact", 2)
    assert [isinstance(each, dspy.LM) for each in lms] == [True, True]
    assert lms[0] is not lms[1]
