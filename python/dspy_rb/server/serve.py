"""The server: hello and describe answered as each arrives, calls on the pool, nested calls on their waiting thread."""

import dataclasses
import platform
from concurrent.futures import ThreadPoolExecutor
from dataclasses import KW_ONLY, dataclass, field
from functools import cached_property
from typing import Final, assert_never, cast

import dspy
from dspy.clients import base_lm

from dspy_rb.server import build, calls, conversion, data, evaluation, facts, standins, traffic
from dspy_rb.server.pulse import Pulse
from dspy_rb.server.ruby import Lost, Ruby, RubyAbort
from dspy_rb.server.slots import NoPermit, Slots
from dspy_rb.server.traffic import Exchange, Halted, Traffic
from dspy_rb.values import Hosting, Malformed, Mismatch
from dspy_rb.wire import lines
from dspy_rb.wire.channel import Channel
from dspy_rb.wire.shapes import (
    LM,
    PACKAGE,
    PROTOCOL,
    CallRequest,
    Cancel,
    Cancelled,
    Completed,
    Describe,
    Described,
    DescribeTool,
    DummyLM,
    Evaluate,
    Evaluated,
    Failed,
    FromRuby,
    Generate,
    Generated,
    Hello,
    Host,
    HostLM,
    Load,
    Loaded,
    Measure,
    Measured,
    Permute,
    Pooled,
    Raised,
    Refused,
    Reply,
    Request,
    Returned,
    Stopped,
    ToolDescribed,
    Welcome,
)

# DSPy's own num_threads (dspy/dsp/utils/settings.py:31).
DEFAULT_THREADS: Final = 8

# Ruby's own answers to a callback, whose id is Python's.
ANSWERS: Final = ("returned", "raised")

# The requests whose DSPy code may call a model, each under its own settings.
type Called = CallRequest | Evaluate | Measure | Generate


def current_component() -> str | None:
    """Name the component of the call running on this thread, for a host's own callbacks."""
    exchange = traffic.current()

    return None if exchange is None else exchange.component


@dataclass
class Server:
    """Answers one channel's requests until the end of its input."""

    channel: Channel
    _: KW_ONLY
    threads: int = DEFAULT_THREADS
    hosting: Hosting | None = None
    _lms: build.LMTable = field(init=False, default_factory=build.LMTable)
    _traffic: Traffic = field(init=False, default_factory=Traffic)
    _fatal: BaseException | None = field(init=False, default=None)

    # Set once the server stops taking requests for a fault: a call still queued then never starts.
    _closing: bool = field(init=False, default=False)

    @cached_property
    def _pool(self) -> ThreadPoolExecutor:
        return ThreadPoolExecutor(self.threads, thread_name_prefix="dspy_rb")

    @cached_property
    def slots(self) -> Slots | None:
        """In attach mode, the host's slots, each held by a model call's frame, which lends its hooks' calls a turn."""
        # The host's ledger holds for at most its threads' worth of model calls at once.
        if self.hosting is None:
            return None

        return Slots(self.threads, self.hosting.deadline)

    @cached_property
    def _pulse(self) -> Pulse:
        return Pulse.started(self.channel, self._traffic)

    @cached_property
    def ruby(self) -> Ruby:
        """The Ruby side, as DSPy's code calls back to it: each nested request served on the thread that waits."""
        return Ruby(self.channel, self._traffic, serve=self._respond)

    @property
    def _stops(self) -> tuple[type[BaseException], ...]:
        return () if self.hosting is None else self.hosting.stops

    def run(self) -> None:
        """Answer each request until the end of input, raising a BaseException that is no declared stop."""
        calls.install()

        # Started before the first line, and stopped at the end of input, when Ruby waits for nothing more.
        pulse = self._pulse

        try:
            for line in self.channel.lines():
                received = lines.read(line)

                if isinstance(received, Malformed):
                    self._refuse(received)
                else:
                    self._take(received)
        finally:
            pulse.stop()

        self.ruby.lose()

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
                self.ruby.deliver(message.id, message)
            case Cancel(of=of):
                self._traffic.cancel(of)
                self.ruby.wake()
            case (
                CallRequest(within=int() as callback)
                | Evaluate(within=int() as callback)
                | Measure(within=int() as callback)
                | Generate(within=int() as callback)
                | Load(within=int() as callback)
            ):
                if not self.ruby.nest(callback, message):
                    reason = f"no callback {callback} is waiting"

                    self.channel.write(lines.line_or_raise(Refused(id=message.id, reason=reason)))
            case CallRequest() | Evaluate() | Measure() | Generate() | Load():
                self._pool.submit(self._call, message, self._traffic.open(message))
            case Hello() | Describe() | DescribeTool() | Permute():
                self._respond(message, self._traffic.open(message))
            case _:
                assert_never(message)

    def _refuse(self, invalid: Malformed) -> None:
        # An answer Ruby could not write whole names a callback of Python's, never a request of Ruby's.
        if invalid.kind in ANSWERS and invalid.reply.id is not None:
            self.ruby.fail(invalid.reply.id, invalid.reply.reason)
        elif invalid.kind != "cancel":
            self.channel.write(lines.line_or_raise(invalid.reply))

    def _call(self, request: Pooled, exchange: Exchange) -> None:
        if self._closing:
            self._traffic.finish(exchange)
            return

        try:
            self._respond(request, exchange)
        except BaseException as fatal:  # noqa: BLE001 - not a declared stop, so it ends the server; run raises it.
            self._fatal = self._fatal or fatal
            self._closing = True
            self.channel.stop()

    def _respond(self, request: Request, exchange: Exchange) -> BaseException | None:
        recorder = facts.Recorder(self.channel, exchange, pulse=self._pulse, slots=self.slots)
        reply, raised = self._reply(request, exchange, recorder)

        # Answered before its reply is written: from then on nothing more starts for it.
        self._traffic.finish(exchange)

        if reply is not None:
            with recorder.settled() as (unrecorded, running):
                self.channel.write(_line(request.id, reply, unrecorded, running))

        return raised

    def _reply(
        self,
        request: Request,
        exchange: Exchange,
        recorder: facts.Recorder,
    ) -> tuple[Reply | None, BaseException | None]:
        try:
            return self._handle(request, exchange, recorder), None
        except Lost as lost:
            # Ruby has gone, so nothing is written.
            return None, lost
        except Halted as halted:
            return Cancelled(id=request.id), halted
        except self._stops as stop:
            return Stopped(id=request.id, stop=facts.stop(stop)), stop
        except lines.RefusedError as refusal:
            return Refused(id=request.id, reason=str(refusal)), refusal
        except (RubyAbort, NoPermit, Exception) as error:  # noqa: BLE001 - a request that raised is answered as failed, with its class.
            return Failed(id=request.id, error=facts.failure(error)), error

    def _handle(self, request: Request, exchange: Exchange, recorder: facts.Recorder) -> Reply:
        match request:
            case Hello():
                return self._welcome(request)
            case Describe():
                built = build.predictor(request.predictor, self.ruby)

                return Described(id=request.id, instruction=facts.instruction(built.leaf))
            case DescribeTool():
                return self._tool(request)
            case CallRequest() | Evaluate() | Measure() | Generate():
                return self._called(request, exchange, recorder)
            case Load():
                return data.load(request)
            case Permute():
                return data.permute(request)

        assert_never(request)

    def _called(self, request: Called, exchange: Exchange, recorder: facts.Recorder) -> Reply:
        match request:
            case CallRequest():
                return self._complete(request, exchange, recorder)
            case Evaluate():
                return self._evaluate(request, exchange, recorder)
            case Measure():
                return self._measure(request, exchange, recorder)
            case Generate():
                return self._generate(request, exchange, recorder)

        assert_never(request)

    def _welcome(self, request: Hello) -> Welcome:
        return Welcome(
            id=request.id,
            protocol=PROTOCOL,
            package=PACKAGE,
            dspy=dspy.__version__,
            python=platform.python_version(),
            host=self._host(),
        )

    def _host(self) -> Host | None:
        if self.hosting is None:
            return None

        return Host(lms=sorted(self.hosting.lms), threads=self.threads)

    def _tool(self, request: DescribeTool) -> ToolDescribed:
        described = standins.tool(request.tool, self.ruby)
        args = {name: conversion.value(schema, f"args.{name}") for name, schema in (described.args or {}).items()}

        return ToolDescribed(id=request.id, args=args, text=str(described))

    def _complete(self, request: CallRequest, exchange: Exchange, recorder: facts.Recorder) -> Completed:
        built = build.predictor(request.predictor, self.ruby)

        with dspy.context(**self._context(request, exchange, recorder)):
            prediction = built.module(**request.inputs)

        return Completed(id=request.id, outputs=conversion.outputs(prediction))

    def _evaluate(self, request: Evaluate, exchange: Exchange, recorder: facts.Recorder) -> Evaluated:
        program = evaluation.program(request.program, self.ruby)
        metric = evaluation.metric(request.metric, self.ruby)

        # Set before any call starts, so each judge's calls go apart from the program's.
        exchange.named = evaluation.judges(metric)

        with dspy.context(**self._context(request, exchange, recorder)):
            return evaluation.evaluate(request, program, metric)

    def _measure(self, request: Measure, exchange: Exchange, recorder: facts.Recorder) -> Measured:
        metric = evaluation.builtin(request.metric)

        exchange.named = evaluation.judges(metric)

        with dspy.context(**self._context(request, exchange, recorder)):
            return evaluation.measure(request, metric)

    def _generate(self, request: Generate, exchange: Exchange, recorder: facts.Recorder) -> Generated:
        context = self._context(request, exchange, recorder)

        # The LM put in force, which a Generate always names: building it again would give a DummyLM of its own.
        lm = cast("dspy.BaseLM", context["lm"])

        # Options pass whole: DSPy's call takes cache and rollout_id as its own and refuses messages= itself
        # (clients/base_lm.py:182-188, clients/execution.py:100-101).
        with dspy.context(**context):
            outputs = lm(request.prompt, **request.options)

        return Generated(
            id=request.id,
            outputs=[conversion.value(output, f"output {index}") for index, output in enumerate(outputs)],
        )

    def _context(self, request: Called, exchange: Exchange, recorder: facts.Recorder) -> dict[str, object]:
        context: dict[str, object] = {traffic.KEY: exchange, calls.KEY: recorder}

        # Left as it is when none is named: a host's configured LM serves it, as in DSPy; else it runs with none, as a
        # metric or a Ruby program that calls no model does.
        if request.lm is not None:
            context["lm"] = self._lm(request.lm)

        # A nested call keeps the trace of the thread it is served on, which is that request's own.
        if exchange.parent is None:
            context["trace"] = []

        # A kept LM lives as long as the server, so its history is bounded: to the calls running at once, no fewer,
        # since DSPy trims it by an unlocked check and pop (dspy/clients/base_lm.py:28-30): the server's threads, or an
        # evaluate's workers sharing one predictor. A host's own LMs are the host's.
        if isinstance(request.lm, LM):
            workers = evaluation.threads(request) if isinstance(request, Evaluate) else 0

            context["max_history_size"] = max(self.threads, workers)

        # Left out when absent: passing None would override a host's configured adapter with DSPy's implicit one. A
        # direct call runs under it too, as DSPy's lm(prompt) does; only a DummyLM reads it (adapters/utils.py:24-29).
        if request.adapter is not None:
            context["adapter"] = build.adapter(request.adapter)

        return context

    def _lm(self, description: LM | HostLM | DummyLM) -> dspy.BaseLM:
        hosting = self.hosting

        match description:
            case HostLM(host=name):
                if hosting is None or name not in hosting.lms:
                    reason = f"no host LM named {name}"

                    raise lines.RefusedError(reason)

                return hosting.lms[name]
            case LM():
                self._refuse_client_lms()

                return self._lms.get(description)
            case DummyLM():
                self._refuse_client_lms()

                # It opens no connection, the reason the table keeps an LM, so each request builds its own.
                return build.dummy_lm(description, self.ruby)

        assert_never(description)

    def _refuse_client_lms(self) -> None:
        if self.hosting is not None and not self.hosting.client_lms:
            reason = "this host runs only its own LMs"

            raise lines.RefusedError(reason)


def _line(request: int, reply: Reply, unrecorded: int, running: int) -> str:
    # A reply that spends carries the counts beside the calls written before it.
    counted = reply

    if isinstance(reply, Completed | Evaluated | Measured | Generated | Loaded | Failed | Stopped | Cancelled):
        counted = dataclasses.replace(reply, unrecorded=unrecorded, running=running)

    written = lines.line(counted)

    if not isinstance(written, Mismatch):
        return written

    # A reply Ruby would refuse fails only its own request, naming where it broke.
    return lines.line_or_raise(Failed(id=request, error=facts.broken(written), unrecorded=unrecorded, running=running))


def keep_history(calls: int) -> None:
    """Bound DSPy's global history to `calls` entries, the fewest `calls` threads at once allow."""
    base_lm.MAX_HISTORY_SIZE = calls

    del base_lm.GLOBAL_HISTORY[: max(0, len(base_lm.GLOBAL_HISTORY) - calls)]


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
