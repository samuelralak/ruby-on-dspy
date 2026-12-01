from dspy import BaseLM
from dspy.clients.call_result import CallResult
from dspy.lm15 import Request

class PreparedCall:
    request: Request
    n: int

def prepare(
    lm: BaseLM,
    prompt: str | Request | None,
    options: dict[str, object],
    *,
    cache: bool | None = None,
    rollout_id: object = None,
    asynchronous: bool = False,
) -> PreparedCall: ...
def snapshot_request(request: Request) -> Request: ...
def validate_request(request: Request) -> None: ...
def execute(lm: BaseLM, call: PreparedCall) -> CallResult: ...
async def aexecute(lm: BaseLM, call: PreparedCall) -> CallResult: ...
