"""A real host Ruby's lifecycle spec attaches to: DSPy serving through dspy_rb.serve on one thread, or the number given.

Its LM's own callback stops the first call, which so keeps one permit. Run as a script, given the two ends Ruby holds
the others of, the stand-in provider's URL, and optionally its threads.
"""

import os
import sys
from dataclasses import dataclass, field

import dspy
from dspy.utils.callback import BaseCallback

from dspy_rb import Channel, Hosting, serve
from dspy_rb.__main__ import LITELLM_OFFLINE


class Stop(BaseException):
    """The host's stop, a BaseException as a host's own is."""


@dataclass
class Stopping(BaseCallback):
    """An LM's own callback that stops the first call it sees start, as a ledger stops one past its cap."""

    stopped: list[str] = field(default_factory=list[str])

    def on_lm_start(self, call_id: str, instance: dspy.BaseLM, inputs: dict[str, object]) -> None:
        """Stop the first call."""
        del instance, inputs

        if not self.stopped:
            self.stopped.append(call_id)
            reason = "the cap is reached"

            raise Stop(reason)


def main() -> None:
    """Serve on the ends given, with a permit for each thread and a deadline of 1 s, until Ruby's end of input."""
    requests, replies, provider = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
    threads = int(sys.argv[4]) if sys.argv[4:] else 1

    # Offline as the gem's own Python is, so a priced call fetches no price map.
    for name, value in LITELLM_OFFLINE.items():
        os.environ.setdefault(name, value)

    lm = dspy.LM(
        "openai/gpt-4.1-mini",
        api_base=provider,
        api_key="spec-openai-key",
        model_type="chat",
        cache=False,
        num_retries=0,
        callbacks=[Stopping()],
    )

    for end in (requests, replies):
        os.set_blocking(end, True)

    dspy.configure(adapter=dspy.ChatAdapter())
    serve(Channel.opened(requests, replies), Hosting(lms={"task": lm}, stops=(Stop,), deadline=1.0), threads=threads)


if __name__ == "__main__":
    main()
