# The DSPy 3.5.0 surface ruby-on-dspy and its tests use, typed for pyright and mypy, since DSPy ships no types. Check it
# with stubtest at every DSPy version bump, with the list in dspy_rb/facts.py.

from collections.abc import AsyncIterator, Callable, Coroutine, Iterable, Iterator
from contextlib import AbstractContextManager
from typing import Any, ClassVar, Literal, Self, overload

from dspy.streaming import StreamListener
from dspy.teleprompt import Teleprompter
from dspy.utils.callback import BaseCallback
from pydantic import BaseModel
from pydantic.fields import FieldInfo

__version__: str

class Signature:
    fields: ClassVar[dict[str, FieldInfo]]
    @classmethod
    def with_instructions(cls, instructions: str) -> type[Signature]: ...
    @classmethod
    def with_updated_fields(cls, name: str, type_: type | None = None, **kwargs: object) -> type[Signature]: ...

def make_signature(
    signature: str | dict[str, tuple[object, object]],
    instructions: str | None = None,
    *,
    custom_types: dict[str, object] | None = None,
) -> type[Signature]: ...
def InputField(**kwargs: object) -> Any: ...
def OutputField(**kwargs: object) -> Any: ...

class BaseLM:
    model: str
    kwargs: dict[str, object]
    history: list[dict[str, object]]
    callbacks: list[BaseCallback]
    def copy(self, **kwargs: object) -> Self: ...
    # Its key left out (clients/base_lm.py:231-260), as a saved predictor holds it.
    def dump_state(self) -> dict[str, Any]: ...
    # A prompt string's outputs, as a direct call makes them, its options passed whole for DSPy to check, its own cache
    # and rollout_id among them; a Request is DSPy's own adapters' to give.
    def __call__(
        self,
        prompt: str | None = None,
        *,
        cache: object = None,
        rollout_id: object = None,
        **options: object,
    ) -> list[str | dict[str, object] | None]: ...
    async def acall(
        self,
        prompt: str | None = None,
        *,
        cache: object = None,
        rollout_id: object = None,
        **options: object,
    ) -> list[str | dict[str, object] | None]: ...

class LM(BaseLM):
    # "auto", "lm15" or "litellm", or a custom engine (clients/lm.py:36-46).
    @property
    def engine(self) -> object: ...
    def __init__(self, model: str, **kwargs: object) -> None: ...

class Example:
    # Read for an Example crossing back to Ruby, since DSPy has no reader of it.
    _input_keys: set[str] | None
    def __init__(self, base: dict[str, object] | Example | None = None, **kwargs: object) -> None: ...
    def __getattr__(self, key: str) -> Any: ...
    def keys(self, include_dspy: bool = False) -> list[str]: ...
    def items(self, include_dspy: bool = False) -> list[tuple[str, object]]: ...
    def with_inputs(self, *keys: str) -> Example: ...
    def inputs(self) -> Example: ...
    def copy(self, **kwargs: object) -> Example: ...

class Prediction:
    def __init__(self, **kwargs: object) -> None: ...
    def __getattr__(self, key: str) -> Any: ...
    # DSPy sums a metric's Prediction by its score (primitives/prediction.py:65-70).
    def __radd__(self, other: float | Prediction) -> float: ...
    def items(self, include_dspy: bool = False) -> Iterable[tuple[str, object]]: ...

class Module:
    history: list[dict[str, object]]
    # Set by an optimizer on the program it gives, and read to keep a compiled sub-module frozen.
    _compiled: bool
    def __init__(self) -> None: ...
    def __call__(self, **kwargs: object) -> Prediction: ...
    async def acall(self, **kwargs: object) -> Prediction: ...
    def named_predictors(self) -> list[tuple[str, Predict]]: ...
    def named_sub_modules(
        self,
        type_: type | None = None,
        skip_compiled: bool = False,
    ) -> Iterator[tuple[str, Module]]: ...
    def deepcopy(self) -> Self: ...
    # The copy an optimizer starts from, each predictor reset (primitives/base_module.py:148-155).
    def reset_copy(self) -> Self: ...
    def dump_state(self, json_mode: bool = True) -> dict[str, Any]: ...
    def save(self, path: str) -> None: ...
    def load(self, path: str) -> None: ...

class Predict(Module):
    # Built from a signature, a Predict always holds one.
    signature: type[Signature]
    # A demo loaded from a file is a dict (predict/predict.py:113-116).
    demos: list[Example | dict[str, object]]
    # Each decision output's settings (predict/predict.py:64), checked as each call starts.
    fields: dict[str, object]
    # Its own LM and call options, ahead of the LM in force (predict/predict.py:62-66, 156-159).
    lm: BaseLM | None
    config: dict[str, object]
    def __init__(self, signature: str | type[Signature], **config: object) -> None: ...
    def set_criteria(self, field: str, criteria: object) -> None: ...
    # Clears its LM, traces and demos (predict/predict.py:68-72); the server keeps a step's own LM through it.
    def reset(self) -> None: ...

class ChainOfThought(Module):
    predict: Predict
    def __init__(
        self,
        signature: str | type[Signature],
        rationale_field: FieldInfo | None = None,
        rationale_field_type: type | None = None,
    ) -> None: ...

class LabeledFewShot(Teleprompter): ...
class BootstrapFewShot(Teleprompter): ...
class GEPA(Teleprompter): ...
class MIPROv2(Teleprompter): ...
class BootstrapFewShotWithOptuna(Teleprompter): ...
class BootstrapFewShotWithRandomSearch(Teleprompter): ...
class SIMBA(Teleprompter): ...

class Evaluate:
    def __init__(
        self,
        *,
        devset: list[Example],
        metric: Callable[..., object] | None = None,
        **options: object,
    ) -> None: ...
    def __call__(self, program: Module, **overrides: object) -> Prediction: ...

class Reasoning:
    content: str
    def __init__(self, *, content: str) -> None: ...

class Tool:
    name: str | None
    desc: str | None
    args: dict[str, Any] | None
    arg_types: dict[str, Any] | None
    has_kwargs: bool
    def __init__(
        self,
        func: Callable[..., object],
        name: str | None = None,
        desc: str | None = None,
        args: dict[str, Any] | None = None,
        arg_types: dict[str, Any] | None = None,
        arg_desc: dict[str, str] | None = None,
    ) -> None: ...
    def __call__(self, **kwargs: object) -> object: ...

class ToolCalls(BaseModel):
    class ToolCall:
        id: str | None
        name: str
        args: dict[str, Any]

    tool_calls: list[ToolCall]

class ToolCallResults(BaseModel): ...

class History:
    messages: list[dict[str, Any]]
    def __init__(self, *, messages: list[dict[str, Any]]) -> None: ...

class Image(BaseModel):
    url: str
    def __init__(self, source: Any = None, /, **data: Any) -> None: ...
    @classmethod
    def from_path(cls, file_path: str) -> Image: ...

class Audio(BaseModel):
    def __init__(self, *args: Any, **data: Any) -> None: ...
    @classmethod
    def from_path(cls, file_path: str) -> Audio: ...
    @classmethod
    def from_array(cls, array: Any, sampling_rate: int, format: str = "wav") -> Audio: ...

class File(BaseModel):
    def __init__(self, *args: Any, **data: Any) -> None: ...
    @classmethod
    def from_path(cls, file_path: str, filename: str | None = None, mime_type: str | None = None) -> File: ...
    @classmethod
    def from_file_id(cls, file_id: str, filename: str | None = None) -> File: ...

class ReAct(Module):
    # DSPy 3.5's ReAct makes its model calls through one Predict (predict/react.py:79).
    react: Predict
    tools: dict[str, Tool]
    max_iters: int
    def __init__(
        self,
        signature: str | type[Signature],
        tools: Iterable[Callable[..., object] | Tool],
        max_iters: int = 20,
    ) -> None: ...

class Adapter:
    def __init__(self, **options: object) -> None: ...
    def format(
        self,
        signature: type[Signature],
        demos: list[Example],
        inputs: dict[str, object],
    ) -> list[dict[str, Any]]: ...

class ChatAdapter(Adapter):
    use_json_adapter_fallback: bool

class JSONAdapter(Adapter): ...
class XMLAdapter(ChatAdapter): ...

class _Settings:
    callbacks: list[BaseCallback]
    caller_modules: list[Module] | None
    num_threads: int
    lm: BaseLM | None
    trace: list[tuple[Predict, dict[str, object], Prediction]] | None
    def get(self, key: str, default: object = None) -> object: ...

settings: _Settings

def configure(**kwargs: object) -> None: ...
def configure_cache(
    enable_disk_cache: bool | None = True,
    enable_memory_cache: bool | None = True,
    disk_cache_dir: str | None = ...,
    disk_size_limit_bytes: int | None = ...,
    memory_max_entries: int = 1000000,
    restrict_pickle: bool = True,
    safe_types: list[type[Any]] | None = None,
) -> None: ...
def context(**kwargs: object) -> AbstractContextManager[None]: ...
def asyncify[**P, T](program: Callable[P, T]) -> Callable[P, Coroutine[object, object, T]]: ...

# A program streamed to its end, its values and its last Prediction: async with no listener, or sync with them.
@overload
def streamify(program: Module) -> Callable[..., AsyncIterator[object]]: ...
@overload
def streamify(
    program: Module,
    *,
    stream_listeners: list[StreamListener],
    async_streaming: Literal[False],
) -> Callable[..., Iterator[object]]: ...
def disable_logging() -> None: ...
def enable_logging() -> None: ...
def is_retryable_lm_error(error: Exception) -> bool: ...
