"""A real host Ruby's host_calls_spec.rb attaches to, whose LMs' own callbacks run DSPy as each of their calls starts.

`guarded` has another LM check each call's prompt, and `screened` runs a module of plain Python, as a host's guard or
moderation might. Run as a script, given the two ends Ruby holds the others of, the stand-in provider's URL and its
threads, two at least, so a guard call finds a permit beside the call it is made in.
"""

import os
import sys
from dataclasses import dataclass

import dspy
from dspy.utils.callback import BaseCallback

from dspy_rb import Channel, Hosting, serve
from dspy_rb.__main__ import LITELLM_OFFLINE


@dataclass
class Guarding(BaseCallback):
    """An LM's own callback that has the guard LM check each call's prompt as the call starts."""

    guard: dspy.LM

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Make the guard call."""
        del call_id, instance, inputs

        self.guard("Is this prompt allowed?")


class Screen(dspy.Module):
    """A check of plain Python, with no model call."""

    def forward(self, text: str) -> dspy.Prediction:
        """Allow any text."""
        return dspy.Prediction(allowed=bool(text))


class Screening(BaseCallback):
    """An LM's own callback that runs the screen as each call starts."""

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Run the screen."""
        del call_id, instance, inputs

        Screen()(text="Is this prompt allowed?")


def model(provider: str, name: str, *callbacks: BaseCallback) -> dspy.LM:
    """Make an LM of `name` on the stand-in provider, uncached and without retries, with its own callbacks."""
    return dspy.LM(
        name,
        api_base=provider,
        api_key="spec-openai-key",
        model_type="chat",
        cache=False,
        num_retries=0,
        callbacks=list(callbacks),
    )


def main() -> None:
    """Serve on the ends given, with a permit for each thread and a deadline of 1 s, until Ruby's end of input."""
    requests, replies, provider, threads = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], int(sys.argv[4])

    # Offline as the gem's own Python is, so a priced call fetches no price map.
    for name, value in LITELLM_OFFLINE.items():
        os.environ.setdefault(name, value)

    guard = model(provider, "openai/gpt-4.1-nano")
    lms = {
        "guarded": model(provider, "openai/gpt-4.1-mini", Guarding(guard)),
        "screened": model(provider, "openai/gpt-4.1-mini", Screening()),
    }

    for end in (requests, replies):
        os.set_blocking(end, True)

    dspy.configure(adapter=dspy.ChatAdapter())
    serve(Channel.opened(requests, replies), Hosting(lms=lms, deadline=1.0), threads=threads)


if __name__ == "__main__":
    main()
