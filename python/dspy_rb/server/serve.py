"""The server: hello and describe answered as each arrives, calls on the pool, nested calls on their waiting thread."""

import dataclasses
import platform
import threading
from collections.abc import Mapping
from concurrent.futures import ThreadPoolExecutor
from dataclasses import KW_ONLY, dataclass, field
from functools import cached_property
from typing import Final, assert_never

import dspy

from dspy_rb.server import build, facts, flights
from dspy_rb.server.callbacks import Callbacks, Cancelled, Lost, RubyAbort
from dspy_rb.server.flights import Flight, Flights
from dspy_rb.server.gate import Gate
from dspy_rb.wire import lines
from dspy_rb.wire.channel import Channel
from dspy_rb.wire.shapes import (
    LM,
    PACKAGE,
    PROTOCOL,
    CallRequest,
    Cancel,
    Completed,
    Describe,
    Described,
    Failed,
    FromRuby,
    Hello,
    Host,
    HostLM,
    Raised,
    Refused,
    Reply,
    Request,
    Returned,
    Stopped,
    Welcome,
)
from dspy_rb.wire.shapes import Cancelled as CancelledReply

# DSPy's own num_threads (dspy/dsp/utils/settings.py:31).
DEFAULT_THREADS: Final = 8

# Ruby's own answers to a callback, whose id is Python's.
ANSWERS: Final = ("returned", "raised")


def current_component() -> str | None:
    """Name the component of the call running on this thread, for a host's own callbacks."""
    flight = flights.current()

    return None if flight is None else flight.component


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
    _flights: Flights = field(init=False, default_factory=Flights)
    _fatal: BaseException | None = field(init=False, default=None)

    # Set once the server stops taking requests for a fault: a call still queued then never starts.
    _closing: bool = field(init=False, default=False)

    @cached_property
    def _pool(self) -> ThreadPoolExecutor:
        return ThreadPoolExecutor(self.threads, thread_name_prefix="dspy_rb")

    @cached_property
    def gate(self) -> Gate:
        """The first callback of every model call; in attach mode its permits bound the calls in flight."""
        # The host's ledger holds for at most its threads' worth of model calls at once.
        return Gate(permits=None if self.hosting is None else threading.Semaphore(self.threads))

    @cached_property
    def callbacks(self) -> Callbacks:
        """Ruby's callbacks, each nested request served on the thread that waits for it."""
        return Callbacks(self.channel, serve=self._respond)

    @property
    def _stops(self) -> tuple[type[BaseException], ...]:
        return () if self.hosting is None else self.hosting.stops

    def run(self) -> None:
        """Answer each request until the end of input, raising a BaseException that is no declared stop."""
        if dspy.settings.disable_history or dspy.settings.max_history_size == 0:
            message = "DSPy's history is off; each call's facts are read from it"

            raise ValueError(message)

        for line in self.channel.lines():
            received = lines.read(line)

            if isinstance(received, lines.Malformed):
                self._refuse(received)
            else:
                self._take(received)

        self.callbacks.lose()

        if self._fatal is not None:
            raise self._fatal

    def drain(self, *, cancel: bool = False) -> None:
        """Wait for the calls running, which write their replies; with `cancel`, the calls queued never start."""
        self._closing = self._closing or cancel
        self._pool.shutdown(wait=True, cancel_futures=self._closing)

    def _take(self, message: FromRuby) -> None:
        match message:
            case Returned() | Raised():
                # One whose thread stopped waiting, for a cancel, is dropped.
                self.callbacks.deliver(message.id, message)
            case Cancel(of=of):
                self._flights.cancel(of)
                self.callbacks.wake()
            case CallRequest(within=int() as callback):
                if not self.callbacks.deliver(callback, message):
                    reason = f"no callback {callback} is waiting"

                    self.channel.write(lines.line(Refused(id=message.id, reason=reason)))
            case CallRequest():
                self._pool.submit(self._call, message)
            case Hello() | Describe():
                self._respond(message)
            case _:
                assert_never(message)

    def _refuse(self, invalid: lines.Malformed) -> None:
        # An answer Ruby could not write whole names a callback of Python's, never a request of Ruby's.
        if invalid.kind in ANSWERS and invalid.reply.id is not None:
            self.callbacks.fail(invalid.reply.id, invalid.reply.reason)
        elif invalid.kind != "cancel":
            self.channel.write(lines.line(invalid.reply))

    def _call(self, request: CallRequest) -> None:
        if self._closing:
            return

        try:
            self._respond(request)
        except BaseException as fatal:  # noqa: BLE001 - not a declared stop, so it ends the server; run raises it.
            self._fatal = self._fatal or fatal
            self._closing = True
            self.channel.stop()

    def _respond(self, request: Request, parent: Flight | None = None) -> BaseException | None:
        component = request.component if isinstance(request, CallRequest) else None
        flight = self._flights.open(request.id, component, parent)
        recorder = facts.Recorder(self.channel, flight, permits=self.gate.permits)
        reply, raised = self._reply(request, flight, recorder)

        # Answered before its reply is written: from then on nothing more starts for it.
        self._flights.finish(flight)

        if reply is not None:
            with recorder.settled() as (unrecorded, running):
                self.channel.write(_line(request.id, reply, unrecorded, running))

        return raised

    def _reply(
        self,
        request: Request,
        flight: Flight,
        recorder: facts.Recorder,
    ) -> tuple[Reply | None, BaseException | None]:
        try:
            return self._handle(request, flight, recorder), None
        except Lost as lost:
            # Ruby has gone, so nothing is written.
            return None, lost
        except Cancelled as cancelled:
            return CancelledReply(id=request.id), cancelled
        except self._stops as stop:
            return Stopped(id=request.id, stop=facts.stop(stop)), stop
        except lines.RefusedError as refusal:
            return Refused(id=request.id, reason=str(refusal)), refusal
        except (RubyAbort, Exception) as error:  # noqa: BLE001 - a request that raised is answered as failed, with its class.
            return Failed(id=request.id, error=facts.failure(error)), error

    def _handle(self, request: Request, flight: Flight, recorder: facts.Recorder) -> Reply:
        match request:
            case Hello():
                return self._welcome(request)
            case Describe():
                return Described(id=request.id, instruction=facts.instruction(build.predictor(request.predictor).leaf))
            case CallRequest():
                return self._complete(request, flight, recorder)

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

    def _complete(self, request: CallRequest, flight: Flight, recorder: facts.Recorder) -> Completed:
        built = build.predictor(request.predictor)
        hosts = [each for each in dspy.settings.callbacks if not isinstance(each, Gate | facts.Recorder)]
        context: dict[str, object] = {
            "lm": self._lm(request.lm),
            # The gate first and this request's own recorder last, with a host's own callbacks between them.
            "callbacks": [self.gate, *hosts, recorder],
            flights.KEY: flight,
        }

        # A nested call keeps the trace of the thread it is served on, which is that request's own.
        if flight.parent is None:
            context["trace"] = []

        # A kept LM lives as long as the server: its history keeps what the calls running at once need, no fewer, since
        # DSPy trims it by an unlocked check and pop (dspy/clients/base_lm.py:28-30). A host's own LMs are the host's.
        if isinstance(request.lm, LM):
            context["max_history_size"] = self.threads

        # Left out when absent: passing None would override a host's configured adapter with DSPy's implicit one.
        if request.adapter is not None:
            context["adapter"] = build.adapter(request.adapter)

        with dspy.context(**context):
            prediction = built.module(**request.inputs)

        return Completed(id=request.id, outputs=facts.outputs(prediction))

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


def _line(request: int, reply: Reply, unrecorded: int, running: int) -> str:
    # A reply that spends carries the counts beside the calls written before it.
    counted = reply

    if isinstance(reply, Completed | Failed | Stopped | CancelledReply):
        counted = dataclasses.replace(reply, unrecorded=unrecorded, running=running)

    try:
        return lines.line(counted)
    except ValueError as broken:
        # A reply Ruby would refuse fails only its own request, naming where it broke.
        failed = Failed(id=request, error=facts.failure(broken), unrecorded=unrecorded, running=running)

        return lines.line(failed)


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
