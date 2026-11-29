from collections.abc import Iterator

class Reasoning:
    effort: str
    thinking_budget: int | None

class Config:
    temperature: float | None
    max_tokens: int | None
    reasoning: Reasoning | None

class TextPart:
    text: str
    def __init__(self, text: str) -> None: ...

class Message:
    parts: tuple[object, ...]
    @staticmethod
    def assistant(content: str | list[TextPart]) -> Message: ...

class Request:
    config: Config
    messages: tuple[Message, ...]

class Usage:
    def __init__(
        self,
        input_tokens: int | None = None,
        output_tokens: int | None = None,
        total_tokens: int | None = None,
        cache_read_tokens: int | None = None,
    ) -> None: ...

class Response:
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
