# DSPy's streaming values ruby-on-dspy builds and reads (streaming/messages.py, streaming/streaming_listener.py).

from dataclasses import dataclass
from typing import Any

class StreamListener:
    # The predictor whose stream it reads, as given (streaming/streaming_listener.py:52); None matches by field name.
    predict: Any
    def __init__(
        self,
        signature_field_name: str,
        predict: Any = None,
        predict_name: str | None = None,
        allow_reuse: bool = False,
    ) -> None: ...

@dataclass
class StreamResponse:
    predict_name: str
    signature_field_name: str
    chunk: str
    is_last_chunk: bool

@dataclass
class StatusMessage:
    message: str
