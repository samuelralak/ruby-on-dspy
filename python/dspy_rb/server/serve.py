"""The server: hello and describe answered as each arrives, calls on the pool, nested calls on their waiting thread."""

import dataclasses
import platform
from concurrent.futures import ThreadPoolExecutor
from dataclasses import KW_ONLY, dataclass, field
from functools import cached_property
from typing import Final, assert_never, cast

import dspy
from dspy.propose import grounded_proposer
from dspy.teleprompt import simba_utils

from dspy_rb.server import (
    build,
    calls,
    conversion,
    data,
    evaluation,
    facts,
    media,
    optimization,
    standins,
    state,
    streaming,
    traffic,
)
from dspy_rb.server.pulse import Pulse
from dspy_rb.server.ruby import Lost, Ruby, RubyAbort
from dspy_rb.server.traffic import Exchange, Halted, Traffic
from dspy_rb.values import Malformed, Mismatch
from dspy_rb.wire import lines
from dspy_rb.wire.channel import Channel
from dspy_rb.wire.shapes import (
    CALLED,
    COUNTED,
    LM,
    PACKAGE,
    PROTOCOL,
    Called,
    CallRequest,
    Cancel,
    Cancelled,
    Compile,
    Compiled,
    Completed,
    Describe,
    Described,
    DescribeLM,
    DescribeTool,
    DummyLM,
    Evaluate,
    Evaluated,
    Example,
    Failed,
    FromRuby,
    Generate,
    Generated,
    Hello,
    LMDescribed,
    Load,
    LoadState,
    Make,
    Measure,
    Measured,
    Permute,
    Pooled,
    Raised,
    Refused,
    Reply,
    Request,
    Returned,
    RubyProgram,
    SaveState,
    ToolDescribed,
    Unfit,
    Welcome,
)

# DSPy's own num_threads (dspy/dsp/utils/settings.py:31).
DEFAULT_THREADS: Final = 8

# Ruby's own answers to a callback, whose id is Python's.
ANSWERS: Final = ("returned", "raised")


@dataclass
class Server:
    """Answers one channel's requests until the end of its input."""

    channel: Channel
    _: KW_ONLY
    threads: int = DEFAULT_THREADS
    _traffic: Traffic = field(init=False, default_factory=Traffic)
    _fatal: BaseException | None = field(init=False, default=None)

    # Shared by its requests, so a predictor's own LM keeps its connection as the LM in force does.
    _lms: build.LMTable = field(init=False, default_factory=build.LMTable)

    # Set once the server stops taking requests for a fault: a call still queued then never starts.
    _closing: bool = field(init=False, default=False)

    @cached_property
    def _pool(self) -> ThreadPoolExecutor:
        return ThreadPoolExecutor(self.threads, thread_name_prefix="dspy_rb")

    @cached_property
    def _pulse(self) -> Pulse:
        return Pulse.started(self.channel, self._traffic)

    @cached_property
    def _gate(self) -> standins.Gate:
        return standins.gate(self.ruby)

    @cached_property
    def ruby(self) -> Ruby:
        """The Ruby side, as DSPy's code calls back to it: each nested request served on the thread that waits."""
        return Ruby(self.channel, self._traffic, serve=self._respond)

    def run(self) -> None:
        """Answer each request until the end of input, raising a BaseException a call raised."""
        calls.install()

        # Where MIPROv2's program-aware proposer reads a program's source (dspy/propose/grounded_proposer.py:286).
        setattr(grounded_proposer, "get_dspy_source_code", standins.source_code)  # noqa: B010 - a module's function.

        # Where SIMBA's rule strategy reads a program's class source (dspy/teleprompt/simba_utils.py:144).
        setattr(simba_utils, "inspect", standins.INSPECT)  # noqa: B010 - a module's import.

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
            case Hello() | Describe() | DescribeTool() | DescribeLM() | Permute():
                self._respond(message, self._traffic.open(message))
            case _:
                self._pooled(message)

    def _pooled(self, request: Pooled) -> None:
        if request.within is None:
            self._pool.submit(self._call, request, self._traffic.open(request))
        elif not self.ruby.nest(request.within, request):
            reason = f"no callback {request.within} is waiting"

            self.channel.write(lines.line_or_raise(Refused(id=request.id, reason=reason)))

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
        except BaseException as fatal:  # noqa: BLE001 - it ends the server, and run raises it.
            self._fatal = self._fatal or fatal
            self._closing = True
            self.channel.stop()

    def _respond(self, request: Request, exchange: Exchange) -> BaseException | None:
        gate = self._gate if isinstance(request, CALLED) and request.gated else None
        recorder = facts.Recorder(self.channel, exchange, pulse=self._pulse, gate=gate)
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
            reply = self._handle(request, exchange, recorder)
        except Lost as lost:
            # Ruby has gone, so nothing is written.
            return None, lost
        except Halted as halted:
            return Cancelled(id=request.id), halted
        except lines.RefusedError as refusal:
            return Refused(id=request.id, reason=str(refusal)), refusal
        except state.UnfitError as unfit:
            return Unfit(id=request.id, reason=str(unfit)), unfit
        except (RubyAbort, Exception) as error:  # noqa: BLE001 - a request that raised is answered as failed, with its class.
            return Failed(id=request.id, error=facts.failure(error)), error

        # Stopped still, though code it ran caught the Halted and went on: what it gave was cut short.
        return (Cancelled(id=request.id) if exchange.stopped() else reply), None

    def _handle(self, request: Request, exchange: Exchange, recorder: facts.Recorder) -> Reply:
        reply: Reply

        match request:
            case Hello():
                reply = self._welcome(request)
            case Describe() | DescribeTool() | DescribeLM():
                reply = self._described(request)
            case CallRequest() | Evaluate() | Measure() | Generate() | Compile():
                reply = self._called(request, exchange, recorder)
            case SaveState():
                reply = state.saved(request, self.ruby)
            case LoadState():
                reply = state.loaded(request, self.ruby)
            case Load():
                reply = data.load(request)
            case Permute():
                reply = data.permute(request)
            case Make():
                reply = media.made(request)
            case _:
                assert_never(request)

        return reply

    # DSPy's own view of what Ruby described, read back with no model called.
    def _described(self, request: Describe | DescribeTool | DescribeLM) -> Reply:
        match request:
            case Describe():
                # Its own LM left out: the text never reads it, and only a call raises DSPy's errors in building one.
                built = build.predictor(dataclasses.replace(request.predictor, lm=None), self.ruby, lms=None)

                return Described(id=request.id, instruction=facts.instruction(built.leaf))
            case DescribeTool():
                return self._tool(request)
            case DescribeLM():
                return LMDescribed(id=request.id, kwargs=build.kwargs(request.lm, self.ruby, request.id))

        assert_never(request)

    # A request whose DSPy code may call a model, each under its own context.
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
            case Compile():
                return self._compile(request, exchange, recorder)

        assert_never(request)

    def _welcome(self, request: Hello) -> Welcome:
        return Welcome(
            id=request.id,
            protocol=PROTOCOL,
            package=PACKAGE,
            dspy=dspy.__version__,
            python=platform.python_version(),
        )

    def _tool(self, request: DescribeTool) -> ToolDescribed:
        described = standins.tool(request.tool, self.ruby)
        args = {name: conversion.value(schema, f"args.{name}") for name, schema in (described.args or {}).items()}

        return ToolDescribed(id=request.id, args=args, text=str(described))

    def _complete(self, request: CallRequest, exchange: Exchange, recorder: facts.Recorder) -> Completed:
        # A part of the program copy whose callback asked runs as itself, its demos, text and trace the copy's own.
        routed = standins.part(exchange.program, request.component)

        inputs = cast("dict[str, object]", conversion.retyped(request.inputs, request.typed))

        # A Ruby program, streamed whole, runs as its stand-in, which holds its parts; its forward reads its own inputs.
        if isinstance(request.program, RubyProgram):
            module = build.program(request.program, self.ruby, lms=self._lms)

            exchange.inputs = inputs
        else:
            module = routed or build.predictor(request.program, self.ruby, lms=self._lms).module

            exchange.inputs = conversion.declared(inputs, module.named_predictors()[0][1].signature.fields)

        # DSPy's lm= and config= for this call alone, ahead of the predictor's own (dspy/predict/predict.py:156-159).
        given: dict[str, object] = {} if request.call_lm is None else {"lm": self._lm(request, request.call_lm)}

        if request.call_config is not None:
            given["config"] = build.taken(request.call_config)

        with dspy.context(**self._context(request, exchange, recorder)):
            if request.listeners is None:
                prediction = module(**exchange.inputs, **given)
            else:
                prediction = streaming.streamed(module, request.listeners, exchange, self.channel)

        # Each candidate where DSPy holds several, by its own index (primitives/prediction.py:142-147).
        held = prediction.completions
        several = [held[index] for index in range(len(held))] if held is not None and len(held) > 1 else []
        completions = [Example(record=conversion.outputs(each), typed=conversion.typed(each)) for each in several]

        return Completed(
            id=request.id,
            outputs=conversion.outputs(prediction),
            typed=conversion.typed(prediction),
            completions=completions or None,
        )

    def _evaluate(self, request: Evaluate, exchange: Exchange, recorder: facts.Recorder) -> Evaluated:
        program = build.program(request.program, self.ruby, lms=self._lms)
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

        # Options pass whole: DSPy takes cache and rollout_id and refuses messages= (clients/base_lm.py:182-188).
        with dspy.context(**context):
            outputs = lm(request.prompt, **build.taken(request.options))

        return Generated(
            id=request.id,
            outputs=[conversion.value(output, f"output {index}") for index, output in enumerate(outputs)],
        )

    def _compile(self, request: Compile, exchange: Exchange, recorder: facts.Recorder) -> Compiled:
        with dspy.context(**self._context(request, exchange, recorder)):
            return optimization.compiled(request, self.ruby, lms=self._lms)

    def _context(self, request: Called, exchange: Exchange, recorder: facts.Recorder) -> dict[str, object]:
        context: dict[str, object] = {traffic.KEY: exchange, calls.KEY: recorder}

        # DSPy's one limiter, shared by every stream's own loop, never contended: one stream a pool thread, none nested.
        context["async_max_workers"] = self.threads

        # With none named, a configured LM serves it, as in DSPy, or none does, as for a metric that calls no model.
        if request.lm is not None:
            context["lm"] = self._lm(request, request.lm)

        # A nested call keeps the trace of the thread it is served on, which is that request's own.
        if exchange.parent is None:
            context["trace"] = []

        # A kept LM's history holds every call running at once, as DSPy trims it unlocked (base_lm.py:28-30).
        workers = evaluation.threads(request) if isinstance(request, Evaluate) else 0

        context["max_history_size"] = max(self.threads, workers)

        # Left out when absent, as None would override a configured one; a DummyLM reads it (adapters/utils.py:24-29).
        if request.adapter is not None:
            context["adapter"] = build.adapter(request.adapter)

        return context

    def _lm(self, request: Called, description: LM | DummyLM) -> dspy.BaseLM:
        match description:
            # A compile's own, never shared: an optimizer may write into its LM (dspy/teleprompt/simba_utils.py:22-24).
            case LM() if isinstance(request, Compile):
                return build.lm(description)
            case LM():
                return self._lms.get(description)
            case DummyLM():
                # It opens no connection, the reason the table keeps an LM, so each request builds its own.
                return build.dummy_lm(description, self.ruby, request.id)

        assert_never(description)


def _line(request: int, reply: Reply, unrecorded: int, running: int) -> str:
    # A reply that spends carries the counts beside the calls written before it.
    counted = reply

    if isinstance(reply, COUNTED):
        counted = dataclasses.replace(reply, unrecorded=unrecorded, running=running)

    written = lines.line(counted)

    if not isinstance(written, Mismatch):
        return written

    # A reply Ruby would refuse fails only its own request, naming where it broke.
    return lines.line_or_raise(Failed(id=request, error=facts.broken(written), unrecorded=unrecorded, running=running))
