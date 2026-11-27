from collections.abc import Callable, Collection

class ParallelExecutor:
    def __init__(
        self,
        num_threads: int | None = None,
        max_errors: int | None = None,
        disable_progress_bar: bool = False,
        provide_traceback: bool | None = None,
        compare_results: bool = False,
        timeout: float = 120,
        straggler_limit: int = 3,
    ) -> None: ...
    def execute[T, R](self, function: Callable[[T], R], data: Collection[T]) -> list[R | None]: ...
