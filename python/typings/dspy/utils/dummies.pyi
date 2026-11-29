from dspy import Adapter, BaseLM

class DummyLM(BaseLM):
    def __init__(
        self,
        answers: list[dict[str, object]] | dict[str, dict[str, object]],
        follow_examples: bool = False,
        reasoning: bool = False,
        adapter: Adapter | None = None,
    ) -> None: ...
