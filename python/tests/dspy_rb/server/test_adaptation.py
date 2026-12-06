"""The gem's changes where DSPy's own model list says the provider refuses DSPy's request, and DSPy's request itself."""

import asyncio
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
from tests.support.scripted import recorded, script

if TYPE_CHECKING:
    from dspy.lm15 import Adaptation

type Program = Callable[[], object]
type Options = Mapping[str, object]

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


def capital_lookup(country: str) -> str:
    """Look up a country's capital city."""
    return "Nairobi" if country == "Kenya" else "unknown"


def predict(n: int) -> Program:
    return lambda: dspy.Predict("question -> answer")(**QUESTION, config={"n": n})


def react(turns: int) -> Program:
    return lambda: dspy.ReAct("question -> answer", tools=[capital_lookup], max_iters=turns)(**QUESTION)


def cot() -> object:
    return dspy.ChainOfThought("question -> answer")(**QUESTION)


def areact() -> object:
    return asyncio.run(dspy.ReAct("question -> answer", tools=[capital_lookup], max_iters=3).acall(**QUESTION))


def apredict() -> object:
    return asyncio.run(dspy.Predict("question -> answer").acall(**QUESTION, config={"n": 2}))


ONE, TWO, FORCED, TURNS = predict(1), predict(2), react(0), react(3)


def run(provider: str, model: str, options: Options, program: Program) -> tuple[list[str], dspy.LM]:
    """Run `program` on `model` at the stand-in, giving each body it sent, byte for byte, and its LM."""
    calls.install()
    script(provider, *RULES)
    base = f"{provider}/v1" if model.startswith("openai/") else provider
    lm = dspy.LM(model, api_base=base, cache=False, num_retries=0, **options)

    with dspy.context(lm=lm):
        program()

    return [request["body"] for request in recorded(provider)], lm


def plain(provider: str, model: str, options: Options, program: Program) -> list[str]:
    """Run `program` as DSPy alone sends it."""

    def made(_: dspy.BaseLM, call: PreparedCall) -> PreparedCall:
        return call

    with pytest.MonkeyPatch.context() as patched:
        patched.setattr(adaptation, "adapted", made)

        return run(provider, model, options, program)[0]


def sent(bodies: list[str]) -> list[dict[str, JsonValue]]:
    """Read each body sent."""
    return [json.loads(body) for body in bodies]


def changes(lm: dspy.LM) -> list[tuple[str, str, object, object]]:
    """Give the changes DSPy's history holds for `lm`'s last call."""
    found = cast("tuple[Adaptation, ...]", lm.history[-1].get("adaptations", ()))

    return [(each.field, each.action, each.asked, each.applied) for each in found]


@pytest.mark.parametrize("model", [OPUS, SONNET])
def test_reacts_last_step_lets_a_model_choose_submit_where_the_list_says_it_refuses_being_made_to(
    provider: str,
    model: str,
) -> None:
    bodies, lm = run(provider, model, {}, FORCED)
    made = [{**body, "tool_choice": {"type": "auto"}} for body in sent(plain(provider, model, {}, FORCED))]
    forced = ("config.tool_choice", "substituted", {"mode": "required", "allowed": ["submit"]}, {"mode": "auto"})

    assert (sent(bodies), changes(lm)) == (made, [forced, DEFAULTED])


def test_dspys_and_a_users_sampling_values_are_left_out_where_the_list_says_the_model_refuses_them(
    provider: str,
) -> None:
    options = {"top_p": 0.9, "top_k": 5}
    bodies, lm = run(provider, SONNET, options, TWO)
    made = [
        {key: value for key, value in body.items() if key not in adaptation.SAMPLING}
        for body in sent(plain(provider, SONNET, options, TWO))
    ]
    dropped = [(f"config.{key}", "dropped", value, None) for key, value in {"temperature": 0.7, **options}.items()]

    assert (sent(bodies), changes(lm)) == (made, [*dropped, DEFAULTED])


def test_dspy_still_forces_reacts_last_step_which_the_listed_models_refuse(provider: str) -> None:
    """Fails once DSPy stops forcing it: then the rule in adaptation.py goes."""
    assert [body["tool_choice"] for body in sent(plain(provider, OPUS, {}, FORCED))] == [
        {"type": "tool", "name": "submit"},
    ]


def test_dspy_still_sends_sampling_values_the_listed_models_refuse(provider: str) -> None:
    """Fails once DSPy or lm15 stops sending them: then the rule in adaptation.py goes."""
    bodies = sent(plain(provider, OPUS, {"top_p": 0.9}, TWO))

    assert [(body["temperature"], body["top_p"]) for body in bodies] == [(0.7, 0.9)] * 2


def test_a_model_the_list_lacks_lm15_cannot_route_or_an_engine_of_ones_own_serves_goes_as_dspy_makes_it() -> None:
    unlisted = ("anthropic/claude-fable-5-2", "openai/claude-opus-5-5", "bedrock/us.anthropic.claude-opus-5-5")
    lms = [
        *map(dspy.LM, (*unlisted, "vertex_ai/claude-opus-5-5", "azure_ai/claude-opus-5-5")),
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
    *grid(
        (OPUS, SONNET),
        *[({**LITE, **options}, ONE) for options in ({}, LOW, HIGH, HOT)],
        (LITE, cot),
        (LITE, TURNS),
    ),
    *grid(("anthropic/claude-sonnet-4-6",), ({**LITE, "temperature": 0.2}, ONE)),
    *grid(("openai/gpt-6-luna",), ({**LITE, "model_type": "responses"}, ONE)),
    *grid((OPUS,), ({}, areact), (HOT, apredict)),
]


def test_every_request_that_works_today_goes_byte_for_byte_as_dspy_alone_sends_it(provider: str) -> None:
    differing = [case[:2] for case in WORKING if run(provider, *case)[0] != plain(provider, *case)]

    assert (len(WORKING), differing) == (73, [])
