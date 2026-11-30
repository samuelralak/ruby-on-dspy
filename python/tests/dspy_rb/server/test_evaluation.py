"""DSPy's Evaluate and metrics served: nested requests, workers and history, and DSPy's own metrics built."""

import importlib.util
import threading
import time
from importlib.machinery import ModuleSpec

import dspy
import pytest
from dspy.clients import base_lm
from dspy.evaluate import SemanticF1, answer_exact_match
from dspy.utils.callback import BaseCallback

from dspy_rb.server import build, evaluation
from dspy_rb.server.serve import Server, keep_history
from dspy_rb.values import Hosting
from dspy_rb.wire.lines import RefusedError
from dspy_rb.wire.shapes import (
    LM,
    Cancelled,
    Completed,
    Evaluate,
    Evaluated,
    EvaluateOptions,
    EvaluateOverrides,
    JsonValue,
    Metric,
    MetricCall,
    RubyMetric,
    RubyProgram,
    Welcome,
)
from tests.support.bounds import WAIT, wait_until
from tests.support.engine import Engine, lm
from tests.support.peer import Peer, Start
from tests.support.programs import predictor

# More than the server's one thread.
WORKERS = 3

DEVSET: list[JsonValue] = [
    {"record": {"question": "First?", "answer": "Paris"}, "input_keys": ["question"]},
    {"record": {"question": "Second?", "answer": "Rome"}, "input_keys": ["question"]},
]


def evaluate(request_id: int, **changes: JsonValue) -> dict[str, JsonValue]:
    """Make an evaluate of a predictor over DEVSET, scored by Ruby's metric `exact`, on the host's LM, on 2 threads."""
    return {
        "id": request_id,
        "kind": "evaluate",
        "program": predictor(),
        "devset": DEVSET,
        "metric": {"ruby": "exact"},
        "lm": {"host": "standin"},
        "adapter": {"kind": "chat", "options": {}},
        "options": {"num_threads": 2},
        "overrides": {},
        **changes,
    }


def hosting(engine: Engine) -> Hosting:
    """Host `engine`'s LM as "standin"."""
    return Hosting(lms={"standin": lm(engine)}, deadline=WAIT)


@pytest.fixture
def served(peer: Peer, running: Start) -> Engine:
    """Serve on a host whose model answers "Paris"."""
    engine = Engine(answers={"answer": "Paris"})

    running(Server(peer.channel, hosting=hosting(engine)))

    return engine


def test_a_request_made_within_the_metric_is_served_on_its_waiting_worker_and_replies_first(
    peer: Peer,
    served: Engine,
) -> None:
    """A judge's call from Ruby's metric runs where DSPy's worker waits, and the evaluate answers after it."""
    peer.send_json(evaluate(4, devset=DEVSET[:1]))
    callback = peer.reply()

    assert isinstance(callback, MetricCall)

    nested: dict[str, JsonValue] = {
        "id": 5,
        "kind": "call",
        "predictor": predictor(),
        "lm": {"host": "standin"},
        "inputs": {"question": "Is Paris right?"},
        "within": callback.id,
    }

    assert peer.ask(nested) == Completed(id=5, outputs={"answer": "Paris"})

    peer.send_json({"id": callback.id, "kind": "returned", "value": 1})

    assert isinstance(peer.reply(), Evaluated)
    assert (len(peer.calls(4)), len(peer.calls(5)), served.threads[1]) == (1, 1, served.threads[0])


def test_dspy_applies_the_calls_overrides_and_hands_its_metadata_to_a_hosts_callbacks(
    peer: Peer,
    running: Start,
) -> None:
    """Made with 2 workers and called with 1, DSPy asks about one example at a time; its callbacks see the metadata."""
    seen: list[object] = []

    class Probe(BaseCallback):
        def on_evaluate_start(self, call_id: str, instance: object, inputs: dict[str, object]) -> None:
            del call_id, instance
            seen.append(inputs["callback_metadata"])

    dspy.configure(callbacks=[Probe()])

    try:
        running(Server(peer.channel, hosting=hosting(Engine())))
        peer.send_json(evaluate(6, overrides={"num_threads": 1, "callback_metadata": {"run": "nightly"}}))

        for _ in DEVSET:
            callback = peer.reply()

            assert isinstance(callback, MetricCall)
            assert peer.reply_within(0.3) is None

            peer.send_json({"id": callback.id, "kind": "returned", "value": 1})

        assert isinstance(peer.reply(), Evaluated)
        assert seen == [{"run": "nightly"}]
    finally:
        dspy.configure(callbacks=[])


@pytest.mark.usefixtures("host_config")
def test_an_evaluate_naming_no_lm_runs_on_the_lm_its_host_configured(peer: Peer, running: Start) -> None:
    """A host's configured LM serves an evaluate that names none, as DSPy runs a program given no LM of its own."""
    configured = Engine(answers={"answer": "Paris"})

    dspy.configure(lm=lm(configured))
    running(Server(peer.channel, hosting=hosting(Engine())))

    scored = evaluate(14, devset=DEVSET[:1], metric={"name": "answer_exact_match"})
    reply = peer.ask({key: value for key, value in scored.items() if key != "lm"})

    assert isinstance(reply, Evaluated)
    assert (reply.score, len(configured.requests)) == (100.0, 1)


def test_a_kept_lms_history_holds_as_many_calls_as_the_evaluate_has_workers(
    peer: Peer,
    running: Start,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Workers share one predictor, whose history holds no fewer calls than they run at once, as DSPy's trim needs."""
    kept = lm(Engine(answers={"answer": "Paris"}))

    def built(_: LM) -> dspy.LM:
        return kept

    monkeypatch.setattr(build, "_lm", built)
    monkeypatch.setattr(base_lm, "GLOBAL_HISTORY", [])
    monkeypatch.setattr(base_lm, "MAX_HISTORY_SIZE", base_lm.MAX_HISTORY_SIZE)
    keep_history(1)
    running(Server(peer.channel, threads=1))
    devset: list[JsonValue] = [{"record": {"question": f"Q{n}?"}, "input_keys": ["question"]} for n in range(6)]

    lm_named: dict[str, JsonValue] = {"model": "openai/m", "options": {}}

    # Made with one worker and called with more: DSPy runs the call's.
    peer.send_json(
        evaluate(7, devset=devset, lm=lm_named, options={"num_threads": 1}, overrides={"num_threads": WORKERS}),
    )

    for _ in devset:
        callback = peer.reply()

        assert isinstance(callback, MetricCall)

        peer.send_json({"id": callback.id, "kind": "returned", "value": 1})

    assert isinstance(peer.reply(), Evaluated)
    assert len(kept.history) == WORKERS
    assert [call.usage is not None for call in peer.calls(7)] == [True] * len(devset)


def test_an_evaluates_workers_are_counted_as_dspy_counts_them() -> None:
    """The call's num_threads unless absent, 0 included, else the evaluate's own; 0 or neither is DSPy's setting."""

    def counted(made: int | None, called: int | None) -> int:
        request = Evaluate(
            id=1,
            program=RubyProgram(ruby="Answering"),
            devset=[],
            metric=RubyMetric(ruby="exact"),
            options=EvaluateOptions(num_threads=made),
            overrides=EvaluateOverrides(num_threads=called),
        )

        return evaluation.threads(request)

    setting = dspy.settings.num_threads

    assert [counted(2, 0), counted(1, WORKERS), counted(2, None), counted(None, None)] == [setting, WORKERS, 2, setting]


def test_dspys_own_metrics_are_built_as_a_python_user_builds_them() -> None:
    """A function bare, or a partial when given options, which DSPy names `partial`; a module with its options."""
    exact = evaluation.builtin(Metric(name="answer_exact_match"))
    fractional = evaluation.builtin(Metric(name="answer_exact_match", frac=0.5))
    semantic = evaluation.builtin(Metric(name="semantic_f1", threshold=0.5, decompositional=True))

    assert exact is answer_exact_match
    assert (type(fractional).__name__, getattr(fractional, "keywords", None)) == ("partial", {"frac": 0.5})
    assert isinstance(semantic, SemanticF1)
    assert vars(semantic)["threshold"] == 0.5  # noqa: PLR2004 - the threshold given.


def test_maths_metric_is_the_method_of_dspys_math_as_a_python_user_takes_it() -> None:
    """DSPy's MATH metric, its method as a loaded MATH gives it, so DSPy names it `metric`; it scores by equivalence."""
    metric = evaluation.builtin(Metric(name="math_metric"))
    example = dspy.Example(question="Half of one?", answer="\\frac{1}{2}")

    assert getattr(metric, "__name__", None) == "metric"
    assert [metric(example, dspy.Prediction(answer=answer)) for answer in ("\\frac12", "0.6")] == [True, False]


def test_maths_metric_is_refused_without_the_data_group(monkeypatch: pytest.MonkeyPatch) -> None:
    """MATH's metric needs math_equivalence, which only the data group installs."""
    found = importlib.util.find_spec

    def missing(name: str, package: str | None = None) -> ModuleSpec | None:
        return None if name == "math_equivalence" else found(name, package)

    monkeypatch.setattr(importlib.util, "find_spec", missing)

    with pytest.raises(RefusedError, match=r"^the data group is not installed: run `dspy-rb setup --with data`$"):
        evaluation.builtin(Metric(name="math_metric"))


def test_a_metric_modules_judges_are_named_by_its_class_and_dspys_path() -> None:
    """A judge's calls go apart from the program's, under the metric's class and the judge's own path."""
    semantic = evaluation.builtin(Metric(name="complete_and_grounded"))
    named = evaluation.judges(semantic)

    assert [name for _, name in named] == [
        "CompleteAndGrounded.completeness_module.predict",
        "CompleteAndGrounded.groundedness_module.predict",
    ]
    assert evaluation.judges(evaluation.builtin(Metric(name="gsm8k_metric"))) == ()


def test_a_cancel_while_a_call_waits_for_a_slot_sends_no_model_call(peer: Peer, running: Start) -> None:
    """In attach mode a call that waited for a slot while its request was cancelled is refused, never sent."""
    gate = threading.Event()
    engine = Engine(gate=gate, answers={"answer": "Paris"})

    # One slot for the evaluate's two workers: the first call holds it, the second waits for it.
    running(Server(peer.channel, threads=1, hosting=hosting(engine)))
    peer.send_json(evaluate(1))
    wait_until(lambda: engine.requests)
    time.sleep(0.2)
    peer.send_json({"kind": "cancel", "of": 1})

    # Lines are taken in order, so once hello is answered the cancel has been taken.
    assert isinstance(peer.ask({"id": 99, "kind": "hello", "protocol": 2}), Welcome)

    gate.set()

    assert peer.reply() == Cancelled(id=1)
    assert len(engine.requests) == 1
