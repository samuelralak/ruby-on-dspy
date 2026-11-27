from collections.abc import Callable

from dspy import Module

class DspyAdapter:
    def __init__(
        self,
        student_module: Module,
        metric_fn: Callable[..., float],
        feedback_map: dict[str, Callable[..., object]],
    ) -> None: ...
    def build_program(self, candidate: dict[str, str]) -> Module: ...
