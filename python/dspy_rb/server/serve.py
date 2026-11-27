"""The server: hello and describe answered as each arrives, each call run on a pool thread under its own context."""

import platform
from collections.abc import Mapping
from concurrent.futures import ThreadPoolExecutor
from contextvars import ContextVar
from dataclasses import KW_ONLY, dataclass, field
from functools import cached_property
from typing import Final, assert_never

import dspy

from dspy_rb.server import build, facts
from dspy_rb.wire import lines
from dspy_rb.wire.channel import Channel
from dspy_rb.wire.shapes import (
    LM,
    PACKAGE,
    PROTOCOL,
    CallRequest,
    Completed,
    Describe,
    Described,
    Failed,
    Hello,
    Host,
    HostLM,
    Refused,
    Reply,
    Request,
    Stopped,
    Welcome,
)

# DSPy's own num_threads (dspy/dsp/utils/settings.py:31).
DEFAULT_THREADS: Final = 8
COMPONENT: ContextVar[str | None] = ContextVar("dspy_rb_component", default=None)


def current_component() -> str | None:
    """Name the component of the call running on this thread, for a host's own callbacks."""
    return COMPONENT.get()


@dataclass(frozen=True, kw_only=True)
class Hosting:
    """A host's side of attach mode: its LMs, its stops, its worst case for one call, and whether clients bring LMs."""

    lms: Mapping[str, dspy.BaseLM]
    deadline: float
    stops: tuple[type[BaseException], ...] = ()

    # A host holds the money, so a client's own LM runs only when the host says so.
    client_lms: bool = False


@dataclass
class Server:
    """Answers one channel's requests until the end of its input."""

    channel: Channel
    _: KW_ONLY
    threads: int = DEFAULT_THREADS
    hosting: Hosting | None = None
    _lms: build.LMs = field(init=False, default_factory=build.LMs)
    _fatal: BaseException | None = field(init=False, default=None)

    # Set once the server stops taking requests for a fault: a call still queued then never starts.
    _closing: bool = field(init=False, default=False)

    @cached_property
    def _pool(self) -> ThreadPoolExecutor:
        return ThreadPoolExecutor(self.threads, thread_name_prefix="dspy_rb")

    @property
    def _stops(self) -> tuple[type[BaseException], ...]:
        return () if self.hosting is None else self.hosting.stops

    def run(self) -> None:
        """Answer each request until the end of input, raising a BaseException that is no declared stop."""
        if dspy.settings.disable_history or dspy.settings.max_history_size == 0:
            message = "DSPy's history is off; each call's facts are read from it"

            raise ValueError(message)

        for line in self.channel.lines():
            try:
                request = lines.read(line)
            except lines.LineError as invalid:
                self.channel.write(lines.line(invalid.reply))
                continue

            # Only calls reach a model; hello and describe never wait behind one.
            if isinstance(request, CallRequest):
                self._pool.submit(self._call, request)
            else:
                self._respond(request)

        if self._fatal is not None:
            raise self._fatal

    def drain(self, *, cancel: bool = False) -> None:
        """Wait for the calls running, which write their replies; with `cancel`, the calls queued never start."""
        self._closing = self._closing or cancel
        self._pool.shutdown(wait=True, cancel_futures=self._closing)

    def _call(self, request: CallRequest) -> None:
        if self._closing:
            return

        try:
            self._respond(request)
        except BaseException as fatal:  # noqa: BLE001 - not a declared stop, so it ends the server; run raises it.
            self._fatal = self._fatal or fatal
            self._closing = True
            self.channel.stop()

    def _respond(self, request: Request) -> None:
        reply = self._reply(request)

        try:
            written = lines.line(reply)
        except ValueError as broken:
            # A reply Ruby would refuse fails only its own request, naming where it broke; its calls count unrecorded.
            dropped = _unrecorded(reply)
            written = lines.line(Failed(id=request.id, error=facts.failure(broken), calls=[], unrecorded=dropped))

        self.channel.write(written)

    def _reply(self, request: Request) -> Reply:
        recorder = facts.Recorder(request.component if isinstance(request, CallRequest) else None)

        try:
            return self._handle(request, recorder)
        except self._stops as stop:
            return Stopped(id=request.id, stop=facts.stop(stop), calls=recorder.calls, unrecorded=recorder.unrecorded)
        except lines.RefusedError as refusal:
            return Refused(id=request.id, reason=str(refusal))
        except Exception as error:  # noqa: BLE001 - a request that raised is answered as failed, with its class.
            return Failed(
                id=request.id,
                error=facts.failure(error),
                calls=recorder.calls,
                unrecorded=recorder.unrecorded,
            )

    def _handle(self, request: Request, recorder: facts.Recorder) -> Reply:
        match request:
            case Hello():
                return self._welcome(request)
            case Describe():
                return Described(id=request.id, instruction=facts.instruction(build.predictor(request.predictor).leaf))
            case CallRequest():
                return self._complete(request, recorder)

        assert_never(request)

    def _welcome(self, request: Hello) -> Welcome:
        return Welcome(
            id=request.id,
            protocol=PROTOCOL,
            package=PACKAGE,
            dspy=dspy.__version__,
            python=platform.python_version(),
            defaults=facts.defaults(),
            host=self._host(),
        )

    def _host(self) -> Host | None:
        if self.hosting is None:
            return None

        return Host(lms=sorted(self.hosting.lms), threads=self.threads, deadline=self.hosting.deadline)

    def _complete(self, request: CallRequest, recorder: facts.Recorder) -> Completed:
        built = build.predictor(request.predictor)
        context: dict[str, object] = {
            "lm": self._lm(request.lm),
            "trace": [],
            # Appended to the configured ones, so a host's own callbacks keep firing.
            "callbacks": [*dspy.settings.callbacks, recorder],
        }

        # A kept LM lives as long as the server: its history keeps what the calls running at once need, no fewer, since
        # DSPy trims it by an unlocked check and pop (dspy/clients/base_lm.py:28-30). A host's own LMs are the host's.
        if isinstance(request.lm, LM):
            context["max_history_size"] = self.threads

        # Left out when absent: passing None would override a host's configured adapter with DSPy's implicit one.
        if request.adapter is not None:
            context["adapter"] = build.adapter(request.adapter)

        component = COMPONENT.set(request.component)

        try:
            with dspy.context(**context):
                prediction = built.module(**request.inputs)
        finally:
            COMPONENT.reset(component)

        return Completed(
            id=request.id,
            outputs=facts.outputs(prediction),
            calls=recorder.calls,
            unrecorded=recorder.unrecorded,
        )

    def _lm(self, description: LM | HostLM) -> dspy.BaseLM:
        hosting = self.hosting

        match description:
            case HostLM(host=name):
                if hosting is None or name not in hosting.lms:
                    reason = f"no host LM named {name}"

                    raise lines.RefusedError(reason)

                return hosting.lms[name]
            case LM():
                if hosting is not None and not hosting.client_lms:
                    reason = "this host runs only its own LMs"

                    raise lines.RefusedError(reason)

                return self._lms.get(description)

        assert_never(description)


def _unrecorded(reply: Reply) -> int:
    match reply:
        case Completed() | Failed() | Stopped():
            return len(reply.calls) + reply.unrecorded
        case _:
            return 0


def serve(channel: Channel, hosting: Hosting, *, threads: int = DEFAULT_THREADS) -> None:
    """Serve the Ruby process a host started until its requests end, then wait for the calls in flight."""
    channel.close_child_ends()
    server = Server(channel, threads=threads, hosting=hosting)

    try:
        server.run()
    except BaseException:
        # A fault stops the taking of requests, but no call is left running, and spending, once serve returns.
        server.drain(cancel=True)
        raise
    else:
        server.drain()
    finally:
        channel.close()
