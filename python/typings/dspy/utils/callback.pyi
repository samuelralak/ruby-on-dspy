from contextvars import ContextVar

from dspy import BaseLM

ACTIVE_CALL_ID: ContextVar[str | None]

class BaseCallback:
    def on_lm_start(self, call_id: str, instance: BaseLM, inputs: dict[str, object]) -> None: ...
    def on_lm_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None: ...
    def on_module_end(self, call_id: str, outputs: object, exception: BaseException | None = None) -> None: ...
