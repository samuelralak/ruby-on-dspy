# The tqdm surface ruby-on-dspy uses, typed for pyright and mypy, since tqdm ships no types.

import threading

class tqdm:
    @classmethod
    def set_lock(cls, lock: threading.RLock) -> None: ...
