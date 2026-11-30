"""The spawned entry: `python -I -m dspy_rb --threads N`, on the two pipes Ruby passes."""

import argparse
import os
import sys
import threading
from typing import Final

import dspy
import tqdm
from dspy.clients import base_lm

from dspy_rb.server.serve import Server
from dspy_rb.values import Spawning
from dspy_rb.wire.channel import Channel

# Unset, LiteLLM fetches its cost map and beta headers from GitHub as it loads, changing requests.
LITELLM_OFFLINE: Final = {
    "LITELLM_OFFLINE_MODE": "true",
    "LITELLM_LOCAL_MODEL_COST_MAP": "True",
    "LITELLM_LOCAL_ANTHROPIC_BETA_HEADERS": "True",
}
DONE: Final = 0
FAILED: Final = 1


def main() -> None:
    """Serve the spawning Ruby process until its requests end, then exit at once."""
    for name, value in LITELLM_OFFLINE.items():
        os.environ.setdefault(name, value)

    # It never forks, and exits by os._exit, which skips multiprocessing's cleanup: the multiprocessing lock tqdm makes
    # for its first bar (tqdm/std.py:115-119), as DSPy's Evaluate draws, would be reported leaked at every exit.
    tqdm.tqdm.set_lock(threading.RLock())
    settings = _settings()

    # Ruby's DSPyRb.config.logging, by DSPy's own switch (dspy/utils/logging_utils.py:40), before DSPy logs a line.
    if not settings.logging:
        dspy.disable_logging()

    # A spawned Python lives as long as its owner, and its DSPy is its own to bound.
    keep_history(settings.threads)
    server = Server(Channel.spawned(), threads=settings.threads)

    try:
        server.run()
    except BaseException as fatal:  # noqa: BLE001 - reported in one line, then the process ends.
        sys.stderr.write(f"dspy-rb: {type(fatal).__name__}: {fatal}\n")
        code = FAILED
    else:
        code = DONE

    # At once: a call in flight must not outlive an owner that is gone.
    os._exit(code)


def keep_history(calls: int) -> None:
    """Bound DSPy's global history to `calls` entries, the fewest `calls` threads at once allow."""
    base_lm.MAX_HISTORY_SIZE = calls

    del base_lm.GLOBAL_HISTORY[: max(0, len(base_lm.GLOBAL_HISTORY) - calls)]


def _settings() -> Spawning:
    parser = argparse.ArgumentParser(prog="python -m dspy_rb")

    parser.add_argument("--threads", type=int, required=True)
    parser.add_argument("--logging", action=argparse.BooleanOptionalAction, default=True)
    arguments = parser.parse_args()
    threads: int = arguments.threads
    logging: bool = arguments.logging

    return Spawning(threads=threads, logging=logging)


if __name__ == "__main__":
    main()
