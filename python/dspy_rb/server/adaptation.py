"""Values DSPy's model list says the provider refuses, sent as it takes them, or the engine drops; each recorded."""

from dataclasses import dataclass, replace
from typing import Final

import dspy
from dspy.clients.call_result import CallResult
from dspy.clients.capabilities import resolve
from dspy.clients.execution import PreparedCall
from dspy.clients.model_metadata import model_info
from dspy.lm15 import Adaptation, ToolChoice, UnknownModelError, UnsupportedFeatureError

# Each rule goes once its test of DSPy's own request (tests/dspy_rb/server/test_adaptation.py) fails.
FORCED: Final = "DSPy's model list says this model refuses a forced tool choice"
FIXED: Final = "DSPy's model list says this model refuses sampling parameters"
ALWAYS: Final = "DSPy's model list says this model always thinks; no off is sent, so it thinks at its default"
SAMPLING: Final = ("temperature", "top_p", "top_k")


@dataclass
class Adapted(PreparedCall):
    """A call whose request went out other than asked, with each change."""

    adaptations: tuple[Adaptation, ...] = ()


def adapted(lm: dspy.BaseLM, call: PreparedCall) -> PreparedCall:
    """Give `call` with what its listing says the provider refuses changed, and what the engine drops noted."""
    listing = _listing(lm)
    config = call.request.config
    choice = config.tool_choice
    reasoning_off = config.reasoning is not None and config.reasoning.effort == "off"
    own_thinking = "thinking" in (config.extensions or {})
    changes: list[Adaptation] = []

    if listing.get("supports_forced_tool_use") is False and choice is not None and choice.mode == "required":
        config = replace(config, tool_choice=ToolChoice(mode="auto", parallel=choice.parallel))
        asked = {"mode": choice.mode, "allowed": list(choice.allowed)}

        changes.append(Adaptation("config.tool_choice", "substituted", FORCED, asked=asked, applied={"mode": "auto"}))

    if listing.get("supports_sampling_params") is False:
        values = {name: getattr(config, name) for name in SAMPLING}

        # lm15 clamps a temperature above 1.0 to 1.0, which these models take (_vendor/lm15/providers/anthropic.py:789).
        refused = {
            name: value for name, value in values.items() if value is not None and (name != "temperature" or value < 1)
        }
        config = replace(config, **dict.fromkeys(refused))

        changes += [Adaptation(f"config.{name}", "dropped", FIXED, asked=value) for name, value in refused.items()]

    # Off sends nothing on lm15 (anthropic.py:833-867) or LiteLLM (transformation.py:1802-1807); a given thinking goes.
    if listing.get("thinking_always_on") is True and reasoning_off and not own_thinking:
        changes.append(Adaptation("config.reasoning", "dropped", ALWAYS, asked={"effort": "off"}))

    if not changes:
        return call

    return Adapted(**vars(replace(call, request=replace(call.request, config=config))), adaptations=tuple(changes))


def made(call: PreparedCall) -> tuple[Adaptation, ...]:
    """Give what the gem changed in `call`'s request, and what it knows the engine drops."""
    return call.adaptations if isinstance(call, Adapted) else ()


def noted(call: PreparedCall, result: CallResult) -> CallResult:
    """Give `result` with the gem's changes to `call` on each reply, before lm15's, as DSPy's history reads them."""
    changes = made(call)

    if not changes:
        return result

    replies = tuple(replace(reply, adaptations=(*changes, *reply.adaptations)) for reply in result.responses)

    return replace(result, responses=replies)


def _listing(lm: dspy.BaseLM) -> dict[str, object]:
    # A custom engine's model, DummyLM's among them, is its own to describe.
    if not isinstance(lm, dspy.LM) or not isinstance(lm.engine, str):
        return {}

    try:
        route = resolve(lm)
    except (UnknownModelError, UnsupportedFeatureError):
        # As DSPy's own lookup (clients/lm.py:310): LiteLLM serves a name or model type lm15 cannot, such as Bedrock's.
        return {}

    # Anthropic refuses what the list marks; Google ignores it (litellm/.../vertex_and_google_ai_studio_gemini.py:949).
    return model_info(route.provider, route.model) if route.provider == "anthropic" else {}
