"""The gem's changes where DSPy's own model list says the provider refuses DSPy's request, and DSPy's request itself."""

import asyncio
import contextlib
import functools
import json
from collections.abc import Callable, Mapping
from typing import TYPE_CHECKING, Final, cast

import dspy
import pytest
from dspy.clients import execution
from dspy.clients.execution import PreparedCall

from dspy_rb.server import adaptation, calls
from dspy_rb.wire.shapes import JsonValue
from tests.support.engine import Engine
from tests.support.peer import Peer
from tests.support.recording import recorder, serving
from tests.support.scripted import recorded, script

if TYPE_CHECKING:
    from dspy.lm15 import Adaptation

type Program = Callable[[], object]
type Options = Mapping[str, object]
type Change = tuple[str, str, object, object]

OPUS: Final = "anthropic/claude-opus-5-5"
SONNET: Final = "anthropic/claude-sonnet-5-5"
QUESTION: Final = {"question": "Capital of Kenya?"}

# A lookup, then submit once its answer is in, or at once when no turns remain.
SUBMIT: Final = {"tool_calls": [{"name": "submit", "args": {"answer": "Nairobi"}}]}
RULES: Final = [
    {"match": "No turns remain", **SUBMIT},
    {"match": "Nairobi", **SUBMIT},
    {"match": "capital_lookup", "tool_calls": [{"name": "capital_lookup", "args": {"country": "Kenya"}}]},
]

# lm15's own change to a Claude call, which follows the gem's.
DEFAULTED: Final = ("config.max_tokens", "defaulted", None, 128000)
UNSENT: Final = ("config.reasoning", "dropped", {"effort": "off"}, None)


def capital_lookup(country: str) -> str:
    """Look up a country's capital city."""
    return "Nairobi" if country == "Kenya" else "unknown"


def predict(n: int) -> Program:
    return lambda: dspy.Predict("question -> answer")(**QUESTION, config={"n": n})


def react(turns: int) -> Program:
    return lambda: dspy.ReAct("question -> answer", tools=[capital_lookup], max_iters=turns)(**QUESTION)


def cot() -> object:
    return dspy.ChainOfThought("question -> answer")(**QUESTION)


def areact(turns: int = 3) -> object:
    return asyncio.run(dspy.ReAct("question -> answer", tools=[capital_lookup], max_iters=turns).acall(**QUESTION))


def apredict() -> object:
    return asyncio.run(dspy.Predict("question -> answer").acall(**QUESTION, config={"n": 2}))


ONE, TWO, FORCED, TURNS, AFORCED = predict(1), predict(2), react(0), react(3), functools.partial(areact, 0)


def run(provider: str, model: str, options: Options, program: Program) -> tuple[list[str], list[Change]]:
    """Run `program` on `model` at the stand-in, giving each body it sent, byte for byte, and each change recorded."""
    calls.install()
    script(provider, *RULES)
    base = f"{provider}/v1" if model.startswith("openai/") else provider
    lm = dspy.LM(model, api_base=base, cache=False, num_retries=0, **options)

    with dspy.context(lm=lm):
        program()

    return [request["body"] for request in recorded(provider)], changes(lm)


def plain(provider: str, model: str, options: Options, program: Program) -> tuple[list[str], list[Change]]:
    """Run `program` as DSPy alone sends it."""

    def made(_: dspy.BaseLM, call: PreparedCall) -> PreparedCall:
        return call

    with pytest.MonkeyPatch.context() as patched:
        patched.setattr(adaptation, "adapted", made)

        return run(provider, model, options, program)


def sent(bodies: list[str]) -> list[dict[str, JsonValue]]:
    """Read each body sent."""
    return [json.loads(body) for body in bodies]


def changes(lm: dspy.LM) -> list[Change]:
    """Give the changes DSPy's history holds for `lm`'s calls."""
    found = [cast("tuple[Adaptation, ...]", entry.get("adaptations", ())) for entry in lm.history]

    return [(each.field, each.action, each.asked, each.applied) for entries in found for each in entries]


@pytest.mark.parametrize("served", [None, 1], ids=["alone", "for Ruby"])
@pytest.mark.parametrize(("model", "program"), [(OPUS, FORCED), (SONNET, FORCED), (OPUS, AFORCED)])
def test_reacts_last_step_lets_a_model_choose_submit_where_the_list_says_it_refuses_being_made_to(
    provider: str,
    peer: Peer,
    model: str,
    program: Program,
    served: int | None,
) -> None:
    """Sync or async, alone or as the call of Ruby's request `served`."""
    with contextlib.nullcontext() if served is None else serving(recorder(peer, served)):
        bodies, made = run(provider, model, {}, program)

    unforced = [{**body, "tool_choice": {"type": "auto"}} for body in sent(plain(provider, model, {}, program)[0])]
    forced = ("config.tool_choice", "substituted", {"mode": "required", "allowed": ["submit"]}, {"mode": "auto"})

    assert (sent(bodies), made) == (unforced, [forced, DEFAULTED])


def test_reacts_last_step_keeps_one_tool_call_at_a_time_when_the_lm_asks(provider: str) -> None:
    """With `parallel_tool_calls: False`, the forced step goes as `auto`, still one call at a time."""
    bodies, _ = run(provider, OPUS, {"parallel_tool_calls": False}, FORCED)

    assert [body["tool_choice"] for body in sent(bodies)] == [{"type": "auto", "disable_parallel_tool_use": True}]


@pytest.mark.parametrize(("options", "program"), [({"top_p": 0.9, "top_k": 5}, TWO), ({"temperature": 0.0}, ONE)])
def test_dspys_and_a_users_sampling_values_are_left_out_where_the_list_says_the_model_refuses_them(
    provider: str,
    options: Options,
    program: Program,
) -> None:
    bodies, made = run(provider, SONNET, options, program)
    kept = [
        {key: value for key, value in body.items() if key not in adaptation.SAMPLING}
        for body in sent(plain(provider, SONNET, options, program)[0])
    ]
    dropped = [(f"config.{key}", "dropped", value, None) for key, value in {"temperature": 0.7, **options}.items()]

    assert (sent(bodies), made) == (kept, [*dropped, DEFAULTED] * len(kept))


def test_dspy_still_forces_reacts_last_step_which_the_listed_models_refuse(provider: str) -> None:
    """Fails once DSPy stops forcing it: then the rule in adaptation.py goes."""
    assert [body["tool_choice"] for body in sent(plain(provider, OPUS, {}, FORCED)[0])] == [
        {"type": "tool", "name": "submit"},
    ]


def test_dspy_still_sends_sampling_values_the_listed_models_refuse(provider: str) -> None:
    """Fails once lm15 stops sending a user's values: then the rule in adaptation.py goes."""
    bodies = sent(plain(provider, OPUS, {"temperature": 0.5, "top_p": 0.9}, ONE)[0])

    assert [(body["temperature"], body["top_p"]) for body in bodies] == [(0.5, 0.9)]


@pytest.mark.parametrize("engine", [{}, {"engine": "litellm"}], ids=["lm15", "LiteLLM"])
@pytest.mark.parametrize("model", [OPUS, SONNET])
def test_none_is_recorded_dropped_where_the_list_says_the_model_always_thinks_its_request_as_dspy_sends_it(
    provider: str,
    model: str,
    engine: Options,
) -> None:
    bodies, made = run(provider, model, {**engine, **NONE}, ONE)
    alone, dspys = plain(provider, model, {**engine, **NONE}, ONE)

    assert (bodies, made) == (alone, [UNSENT, *dspys])


def test_none_is_recorded_after_the_gems_own_changes_and_before_lm15s(provider: str) -> None:
    assert run(provider, SONNET, NONE, TWO)[1] == [("config.temperature", "dropped", 0.7, None), UNSENT, DEFAULTED] * 2


def test_none_keeps_dspys_request_and_cache_key_where_the_list_says_the_model_always_thinks() -> None:
    lm = dspy.LM(OPUS, reasoning_effort="none")

    def made(_: dspy.BaseLM, call: PreparedCall) -> PreparedCall:
        return call

    calls.install()
    noted = execution.prepare(lm, "Capital of Kenya?", {})

    with pytest.MonkeyPatch.context() as patched:
        patched.setattr(adaptation, "adapted", made)
        alone = execution.prepare(lm, "Capital of Kenya?", {})

    assert (noted.request, noted.key(lm), len(adaptation.made(noted))) == (alone.request, alone.key(lm), 1)


@pytest.mark.parametrize("engine", [{}, {"engine": "litellm"}], ids=["lm15", "LiteLLM"])
def test_dspy_still_sends_nothing_for_none_where_the_model_always_thinks(provider: str, engine: Options) -> None:
    """Fails once DSPy sends an off for it: then the note in adaptation.py goes."""
    assert plain(provider, OPUS, {**engine, **NONE}, ONE)[0] == plain(provider, OPUS, engine, ONE)[0]


def test_a_model_the_list_lacks_lm15_cannot_route_or_an_engine_of_ones_own_serves_goes_as_dspy_makes_it() -> None:
    unlisted = ("anthropic/claude-fable-5-2", "openai/claude-opus-5-5", "bedrock/us.anthropic.claude-opus-5-5")
    lms = [
        *map(dspy.LM, (*unlisted, "vertex_ai/claude-opus-5-5", "azure_ai/claude-opus-5-5")),
        dspy.LM("openai/gpt-3.5-turbo-instruct", model_type="text"),
        dspy.LM(OPUS, engine=Engine()),
    ]

    calls.install()
    made = [execution.prepare(lm, "Capital of Kenya?", {"temperature": 0.5}) for lm in lms]

    assert [(call.request.config.temperature, adaptation.made(call)) for call in made] == [(0.5, ())] * len(lms)


def grid(models: tuple[str, ...], *cases: tuple[Options, Program]) -> list[tuple[str, Options, Program]]:
    """Give each case on each model."""
    return [(model, options, program) for model in models for options, program in cases]


OPENAI: Final = ("openai/gpt-6-luna", "openai/gpt-5.6-luna", "openai/gpt-5.5")
CLAUDE: Final = ("anthropic/claude-sonnet-4-6", "anthropic/claude-opus-4-6", "anthropic/claude-haiku-4-5")
ON: Final = ("anthropic/claude-haiku-5-5", "anthropic/claude-opus-5", "anthropic/claude-sonnet-5")
GEMINI: Final = ("gemini/gemini-3.5-flash", "gemini/gemini-3.1-pro-preview")
EFFORTS: Final = [{"reasoning_effort": effort} for effort in ("none", "low", "medium", "high", "xhigh")]
NONE, LOW, HIGH = EFFORTS[0], EFFORTS[1], EFFORTS[3]
HOT, COLD, LITE = {"temperature": 1.0}, {"temperature": 0.0}, {"engine": "litellm"}

# Requests that work today, every one sent as DSPy alone sends it.
WORKING: Final = [
    *grid(OPENAI, *[(effort, ONE) for effort in EFFORTS], ({}, cot), ({}, FORCED), (HOT, TWO)),
    *grid(CLAUDE, ({**COLD, "top_p": 0.9}, ONE), ({}, TWO), ({}, FORCED), (NONE, ONE), (HIGH, ONE)),
    *grid(ON, ({}, FORCED), (NONE, ONE)),
    *grid(GEMINI, ({}, ONE), ({}, cot), (COLD, ONE), ({}, TWO), ({}, FORCED), (NONE, ONE)),
    *grid(("gemini/gemini-3.7-flash",), ({**COLD, "top_p": 0.9}, ONE), ({}, TWO)),
    *grid(
        (OPUS, SONNET),
        *[({**LITE, **options}, ONE) for options in ({}, LOW, HIGH, HOT)],
        (LITE, cot),
        (LITE, TURNS),
    ),
    *grid(("anthropic/claude-sonnet-4-6",), ({**LITE, "temperature": 0.2}, ONE)),
    *grid(("openai/gpt-6-luna",), ({**LITE, "model_type": "responses"}, ONE)),
    *grid((OPUS,), ({}, areact), (HOT, apredict), ({"tool_choice": "auto"}, TURNS)),
    *grid((SONNET,), ({**NONE, "thinking": {"type": "between_tools"}}, ONE)),
]


def test_every_request_that_works_today_goes_and_is_recorded_as_dspy_alone_sends_it(provider: str) -> None:
    differing = [case[:2] for case in WORKING if run(provider, *case) != plain(provider, *case)]

    assert (len(WORKING), differing) == (77, [])
