from collections.abc import Iterator

from dspy import Adapter, BaseLM

class DummyLM(BaseLM):
    # A list is held as an iterator of it, a dict as given (utils/dummies.py:80-82).
    answers: Iterator[dict[str, object]] | dict[str, dict[str, object]]
    follow_examples: bool
    reasoning: bool
    adapter: Adapter | None
    def __init__(
        self,
        answers: list[dict[str, object]] | dict[str, dict[str, object]],
        follow_examples: bool = False,
        reasoning: bool = False,
        adapter: Adapter | None = None,
    ) -> None: ...
