"""The spawned entry: `python -I -m dspy_rb --threads N`, on the two pipes Ruby passes."""

import argparse
import json
import logging
import os
import sys
import threading
from typing import Final

import dspy
import tqdm
from dspy.clients import base_lm

from dspy_rb.server.serve import Server
from dspy_rb.values import CacheOptions, Spawning
from dspy_rb.wire.channel import Channel

# Unset, LiteLLM fetches its cost map and beta headers from GitHub as it loads, changing requests.
LITELLM_OFFLINE: Final = {
    "LITELLM_OFFLINE_MODE": "true",
    "LITELLM_LOCAL_MODEL_COST_MAP": "True",
    "LITELLM_LOCAL_ANTHROPIC_BETA_HEADERS": "True",
}
DONE: Final = 0
FAILED: Final = 1

# DSPy's logger whose "Type mismatch" warning prints a mistyped input whole (dspy/predict/predict.py:222-229).
INPUTS: Final = logging.getLogger("dspy.predict.predict")
MEDIA: Final = (dspy.Image, dspy.Audio, dspy.File)
LONG: Final = 200

# DSPy's logger whose warning its own cache build logs when the disk won't open (dspy/clients/__init__.py:13, 75).
CACHE_LOG: Final = logging.getLogger("dspy.clients")


def main() -> None:
    """Serve the spawning Ruby process until its requests end, then exit at once."""
    for name, value in LITELLM_OFFLINE.items():
        os.environ.setdefault(name, value)

    # os._exit skips multiprocessing's cleanup, so tqdm's own lock (tqdm/std.py:115-119) would be reported leaked.
    tqdm.tqdm.set_lock(threading.RLock())
    settings = _settings()

    # Ruby's DSPyRb.config.logging, by DSPy's own switch (dspy/utils/logging_utils.py:40), before DSPy logs a line.
    if not settings.logging:
        dspy.disable_logging()

    INPUTS.addFilter(shown)

    # Ruby's DSPyRb.config.cache, once, as DSPy starts; unset, DSPy builds its default cache when first read.
    if settings.cache is not None:
        build_cache(settings.cache)

    # A spawned Python lives as long as its owner, and its DSPy is its own to bound.
    keep_history(settings.threads)
    server = Server(Channel.spawned(), threads=settings.threads)

    try:
        server.run()
    except BaseException as fatal:  # noqa: BLE001 - reported in one line, then the process ends.
        sys.stderr.write(f"ruby-on-dspy: {type(fatal).__name__}: {fatal}\n")
        code = FAILED
    else:
        code = DONE

    # At once: a call in flight must not outlive an owner that is gone.
    os._exit(code)


def keep_history(calls: int) -> None:
    """Bound DSPy's global history to `calls` entries, the fewest `calls` threads at once allow."""
    base_lm.MAX_HISTORY_SIZE = calls

    del base_lm.GLOBAL_HISTORY[: max(0, len(base_lm.GLOBAL_HISTORY) - calls)]


def build_cache(given: CacheOptions) -> None:
    """Build DSPy's cache as given, on memory alone where its disk won't open, as DSPy's default build falls back."""
    try:
        dspy.configure_cache(**given)
    except Exception as failed:  # noqa: BLE001 - as DSPy's own build catches it (dspy/clients/__init__.py:73-82).
        CACHE_LOG.warning("Failed to initialize disk cache, falling back to memory-only cache: %s", failed)
        memory: CacheOptions = {**given, "enable_disk_cache": False}

        dspy.configure_cache(**memory)


def shown(record: logging.LogRecord) -> bool:
    """Show a log line's media by DSPy's own repr and any long text by its start and length, never whole."""
    if isinstance(record.args, tuple):
        record.args = tuple(short(repr(each) if isinstance(each, MEDIA) else each) for each in record.args)

    return True


def short(value: object) -> object:
    """Text past LONG characters, such as a photo's base64, cut to its start and its length."""
    return f"{value[:40]}... ({len(value)} characters)" if isinstance(value, str) and len(value) > LONG else value


def _settings() -> Spawning:
    parser = argparse.ArgumentParser(prog="python -m dspy_rb")

    parser.add_argument("--threads", type=int, required=True)
    parser.add_argument("--logging", action=argparse.BooleanOptionalAction, default=True)
    parser.add_argument("--cache", type=json.loads)
    arguments = parser.parse_args()
    threads: int = arguments.threads
    logging: bool = arguments.logging
    cache: CacheOptions | None = arguments.cache

    return Spawning(threads=threads, logging=logging, cache=cache)


if __name__ == "__main__":
    main()
