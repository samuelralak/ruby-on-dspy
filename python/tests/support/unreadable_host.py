"""A real host Ruby's host_calls_spec.rb attaches to: the stopping host, run as it is, its calls' facts unreadable.

An internal the recorder reads fails as if DSPy had moved it, once the gem has installed and proven its seams, so each
call is unrecorded: counted in its reply, or, for one that ends after the reply, written as a line with no call.
"""

import runpy
from pathlib import Path

from dspy_rb.server import calls, facts


def moved(*_: object) -> None:
    """Fail as a moved internal would."""
    message = "an internal DSPy moved"

    raise KeyError(message)


if __name__ == "__main__":
    calls.install()

    # The environment the host runs on has no pytest to plant it with.
    setattr(facts, "_settings", moved)  # noqa: B010 - an internal replaced, which no type checker types.

    # Each fault is logged with its traceback, which the specs' output has no use for.
    facts.LOGGER.disabled = True

    runpy.run_path(str(Path(__file__).with_name("stopping_host.py")), run_name="__main__")
