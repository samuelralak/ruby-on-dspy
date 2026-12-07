from collections.abc import Iterator, Sequence
from dataclasses import dataclass
from pathlib import Path
from typing import Any

class Reasoning:
    effort: str
    thinking_budget: int | None

class ToolChoice:
    mode: str
    allowed: tuple[str, ...]
    parallel: bool | None
    def __init__(self, mode: str = "auto", allowed: str | Sequence[str] = (), parallel: bool | None = None) -> None: ...

@dataclass(frozen=True, match_args=False)
class Config:
    temperature: float | None
    max_tokens: int | None
    reasoning: Reasoning | None
    tool_choice: ToolChoice | None
    top_p: float | None
    top_k: int | None
    extensions: dict[str, Any] | None

@dataclass(frozen=True)
class CacheConfig:
    mode: str = "auto"
    retention: str | None = None
    key: str | None = None
    prefix_until_index: int | None = None
    prefix: str | None = None
    resource: str | None = None

class Adaptation:
    field: str
    action: str
    reason: str
    asked: Any
    applied: Any
    def __init__(self, field: str, action: str, reason: str, asked: Any = None, applied: Any = None) -> None: ...

class Resolution:
    provider: str
    model: str

class UnknownModelError(Exception): ...
class UnsupportedFeatureError(Exception): ...

class TextPart:
    text: str
    def __init__(self, text: str) -> None: ...

class ImagePart:
    media_type: str
    data: str | None
    url: str | None
    def __init__(self, *, data: str | None = None, url: str | None = None, path: Path | None = None) -> None: ...

class AudioPart:
    media_type: str
    data: str | None

class DocumentPart:
    media_type: str
    data: str | None
    file_id: str | None

class Message:
    parts: tuple[object, ...]
    @staticmethod
    def user(content: str | list[object]) -> Message: ...
    @staticmethod
    def tool(results: str, output: list[object] | None = None, *, is_error: bool = False) -> Message: ...
    @staticmethod
    def assistant(content: str | list[TextPart]) -> Message: ...

@dataclass(frozen=True, match_args=False)
class Request:
    config: Config
    messages: tuple[Message, ...]
    system: str | tuple[object, ...] | None
    def __init__(self, model: str, messages: tuple[Message, ...], system: tuple[object, ...] | None = None) -> None: ...

class Usage:
    def __init__(
        self,
        input_tokens: int | None = None,
        output_tokens: int | None = None,
        total_tokens: int | None = None,
        cache_read_tokens: int | None = None,
    ) -> None: ...

@dataclass(frozen=True, match_args=False)
class Response:
    adaptations: tuple[Adaptation, ...]
    def __init__(
        self,
        id: str | None,
        model: str,
        message: Message,
        finish_reason: str,
        usage: Usage,
        provider_data: dict[str, object] | None = None,
    ) -> None: ...

class RateLimitError(Exception):
    def __init__(self, message: str = "", *, provider: str | None = None, retry_after: float | None = None) -> None: ...

def response_to_events(response: Response) -> Iterator[object]: ...
