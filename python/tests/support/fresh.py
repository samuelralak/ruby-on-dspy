"""What a test runs in a Python of its own, where the gem is not yet installed, the case its argument names."""

import json
import os
import sys
from collections.abc import Callable

import dspy
from dspy.clients import execution
from dspy.lm15 import Request

from dspy_rb.server import calls, facts
from dspy_rb.server.traffic import Exchange
from dspy_rb.wire.channel import Channel
from tests.support.engine import Engine
from tests.support.recording import replied, serving


def forked() -> dict[str, object]:
    """Fork inside a request, the child calling there, then in a request of its own: what each channel heard."""
    recorder, lines = _recorder()
    model = dspy.LM("standin/model", engine=Engine(raw="ok"), cache=False, num_retries=0)
    heard, telling = os.pipe()
    child = None

    with serving(recorder):
        child = os.fork()

        if child == 0:
            os.write(telling, json.dumps(_served(model)).encode())
            os._exit(0)

    os.close(telling)
    _, status = os.waitpid(child, 0)

    with os.fdopen(heard) as told:
        seen = json.loads(told.read())

    return {"child": os.waitstatus_to_exitcode(status), **seen, "lines": lines(), "counts": list(replied(recorder))}


def _served(model: dspy.LM) -> dict[str, object]:
    # In the child: a call in the request it inherited, then one in a request it serves on a channel of its own.
    inherited = model("in the parent's request")
    recorder, lines = _recorder()

    with serving(recorder):
        own = model("in the child's own request")

    return {"answered": inherited == own == ["ok"], "own": lines(), "own_counts": list(replied(recorder))}


def moved(seam: str = "execute") -> dict[str, object]:
    """Install on a DSPy whose call no longer looks one seam up as it runs: its send point, or its prepare."""
    original = dspy.BaseLM.__call__
    found = {name: getattr(execution, name) for name in ("prepare", "execute", "aexecute")}
    reset = dspy.Predict.reset

    def bound(lm: dspy.BaseLM, prompt: str) -> object:
        # That seam as it was found once, not looked up at the call: its wrap would never see a call.
        prepare = found["prepare"] if seam == "prepare" else execution.prepare
        send = found["execute"] if seam == "execute" else execution.execute

        return send(lm, prepare(lm, prompt, {}))

    setattr(dspy.BaseLM, "__call__", bound)  # noqa: B010 - a method replaced, which no type checker types.

    try:
        calls.install()
    except RuntimeError as refused:
        return {
            "refused": str(refused).split(":", 1)[0],
            "put_back": all(getattr(execution, name) is held for name, held in found.items())
            and dspy.Predict.reset is reset,
            "installed": calls.SEAMS.installed,
        }
    finally:
        setattr(dspy.BaseLM, "__call__", original)  # noqa: B010 - as above.

    return {"refused": None}


def unchecked() -> dict[str, object]:
    """Install on a DSPy that takes a request as its snapshot found once, before the check sees it."""
    validate, snapshot = execution.validate_request, execution.snapshot_request

    def taken(request: Request) -> None:
        validate(request)
        snapshot(request)

    setattr(execution, "validate_request", taken)  # noqa: B010 - a module's function replaced, which no type checker types.

    try:
        calls.install()
    except RuntimeError as refused:
        return {
            "refused": str(refused),
            "put_back": execution.snapshot_request is snapshot,
            "installed": calls.SEAMS.installed,
        }
    finally:
        setattr(execution, "validate_request", validate)  # noqa: B010 - as above.

    return {"refused": None}


def _recorder() -> tuple[facts.Recorder, Callable[[], int]]:
    # A recorder on a pipe the case reads back, counting the lines it holds, the gem installed as a server would.
    requests, replies = os.pipe()

    os.set_blocking(requests, False)
    channel = Channel.opened(requests, replies)

    calls.install()

    def lines() -> int:
        return (channel.requests.read(1_000_000) or b"").count(b"\n")

    return facts.Recorder(channel, Exchange(1)), lines


def main() -> None:
    """Run the case named by the first argument, printing what it saw."""
    cases = {"fork": forked, "moved": moved, "unprepared": lambda: moved("prepare"), "unchecked": unchecked}
    seen = cases[sys.argv[1]]()

    sys.stdout.write(json.dumps(seen) + "\n")
