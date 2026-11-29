"""Seconds a test waits for any one thing, and waiting for a condition within them."""

import time
from collections.abc import Callable
from typing import Final

# Seconds a test waits for one line of Python's before it fails.
WAIT: Final = 10


def wait_until(condition: Callable[[], object], seconds: float = WAIT) -> None:
    """Return once `condition` holds; a test fails rather than waits for good."""
    ends = time.monotonic() + seconds

    while not condition():
        if time.monotonic() > ends:
            message = f"not within {seconds} s"

            raise TimeoutError(message)

        time.sleep(0.01)
