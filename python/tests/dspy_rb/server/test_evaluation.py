"""DSPy's Evaluate served: a predictor scored by Ruby's metric, each example asked about, DSPy's score and results."""

import importlib.util
import json
import threading
import time
from importlib.machinery import ModuleSpec
from pathlib import Path

import dspy
import pytest
from dspy.clients import base_lm
from dspy.evaluate import SemanticF1, answer_exact_match
from dspy.utils.callback import BaseCallback

from dspy_rb.server import build, evaluation, facts
from dspy_rb.server.serve import Server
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
    Measured,
    Metric,
    MetricCall,
    ProgramCall,
    Result,
    RubyMetric,
    RubyProgram,
    Score,
    Welcome,
)
from tests.conftest import Start
from tests.support.bounds import WAIT, wait_until
from tests.support.engine import Engine, lm
from tests.support.peer import Peer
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


def asked(peer: Peer, count: int) -> dict[str, MetricCall]:
    """Read `count` metric callbacks, by their example's question."""
    calls = [peer.reply() for _ in range(count)]

    assert all(isinstance(each, MetricCall) for each in calls)

    return {str(each.example.record["question"]): each for each in calls if isinstance(each, MetricCall)}


@pytest.fixture
def served(peer: Peer, running: Start) -> Engine:
    """Serve on a host whose model answers "Paris"."""
    engine = Engine(answers={"answer": "Paris"})

    running(Server(peer.channel, hosting=hosting(engine)))

    return engine


def test_rubys_metric_is_asked_about_each_example_and_dspys_score_and_rows_come_back(
    peer: Peer,
    served: Engine,
) -> None:
    """Each example is asked about with the outputs for it; DSPy sums a value and a prediction alike, in order."""
    peer.send_json(evaluate(1))
    metric = asked(peer, 2)

    assert (metric["First?"].request, metric["First?"].prediction) == (1, {"answer": "Paris"})
    assert metric["Second?"].example.input_keys == ["question"]

    peer.send_json({"id": metric["First?"].id, "kind": "returned", "value": True})
    peer.send_json({"id": metric["Second?"].id, "kind": "returned", "prediction": {"score": 0.5, "feedback": "half"}})

    assert peer.reply() == Evaluated(
        id=1,
        score=75.0,
        results=[
            Result(prediction={"answer": "Paris"}, score=Score(value=True)),
            Result(prediction={"answer": "Paris"}, score=Score(prediction={"score": 0.5, "feedback": "half"})),
        ],
    )
    assert (len(peer.calls(1)), len(served.requests)) == (2, 2)


def test_a_raising_metric_fails_its_row_with_dspys_failure_score(peer: Peer, served: Engine) -> None:
    """A Ruby error is one DSPy handles: the row scores failure_score and its prediction is DSPy's empty one."""
    del served
    peer.send_json(evaluate(2, options={"num_threads": 1, "failure_score": 0.25}))
    error: dict[str, JsonValue] = {"ruby_class": "ArgumentError", "message": "no", "fatal": False}

    for _ in DEVSET:
        callback = peer.reply()

        assert isinstance(callback, MetricCall)

        peer.send_json({"id": callback.id, "kind": "raised", "error": error})

    reply = peer.reply()

    assert isinstance(reply, Evaluated)
    assert (reply.score, reply.results) == (25.0, [Result(prediction={}, score=Score(value=0.25))] * 2)


def test_the_metric_is_named_in_dspys_saved_file_as_ruby_names_it(peer: Peer, served: Engine, tmp_path: Path) -> None:
    """DSPy names the score's key after the metric's own name, which is Ruby's."""
    del served
    saved = tmp_path / "out.json"

    peer.send_json(evaluate(3, options={"num_threads": 1, "save_as_json": str(saved)}))

    for _ in DEVSET:
        callback = peer.reply()

        assert isinstance(callback, MetricCall)

        peer.send_json({"id": callback.id, "kind": "returned", "value": 1})

    assert isinstance(peer.reply(), Evaluated)
    assert [row["exact"] for row in json.loads(saved.read_text())] == [1, 1]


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


def test_a_ruby_program_is_called_back_with_each_examples_inputs_and_its_prediction_scored(
    peer: Peer,
    served: Engine,
) -> None:
    """DSPy calls Ruby's program on an example's inputs, then the metric on the prediction Ruby gave."""
    peer.send_json(evaluate(8, devset=DEVSET[:1], program={"ruby": "Answering"}))
    program = peer.reply()

    assert program == ProgramCall(id=1, request=8, inputs={"question": "First?"})

    peer.send_json({"id": program.id, "kind": "returned", "prediction": {"answer": "Lyon"}})
    metric = peer.reply()

    assert isinstance(metric, MetricCall)
    assert metric.prediction == {"answer": "Lyon"}

    peer.send_json({"id": metric.id, "kind": "returned", "value": 0})

    assert peer.reply() == Evaluated(
        id=8,
        score=0.0,
        results=[Result(prediction={"answer": "Lyon"}, score=Score(value=0))],
    )
    assert served.requests == []


def test_a_metric_or_a_ruby_program_that_calls_no_model_runs_with_no_lm_named(peer: Peer, served: Engine) -> None:
    """DSPy's own metric that calls no model, and a Ruby program Ruby scores, run with no LM, as DSPy runs them."""
    exact: dict[str, JsonValue] = {
        "id": 12,
        "kind": "measure",
        "metric": {"name": "answer_exact_match"},
        "example": {"record": {"answer": "Paris"}},
        "prediction": {"answer": "Paris"},
    }
    scored = evaluate(13, devset=DEVSET[:1], program={"ruby": "Answering"})
    answers: list[tuple[type[ProgramCall | MetricCall], dict[str, JsonValue]]] = [
        (ProgramCall, {"prediction": {"answer": "Paris"}}),
        (MetricCall, {"value": 1}),
    ]

    assert peer.ask(exact) == Measured(id=12, score=Score(value=True))

    peer.send_json({key: value for key, value in scored.items() if key != "lm"})

    for kind, answer in answers:
        callback = peer.reply()

        assert isinstance(callback, kind)

        peer.send_json({"id": callback.id, "kind": "returned", **answer})

    reply = peer.reply()

    assert isinstance(reply, Evaluated)
    assert (reply.score, served.requests) == (100.0, [])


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
    """Workers share one predictor, whose history keeps each call's entry until it is read: no call loses its facts."""
    kept = lm(Engine(answers={"answer": "Paris"}))

    def built(_: LM) -> dspy.LM:
        return kept

    monkeypatch.setattr(build, "_lm", built)
    monkeypatch.setattr(base_lm, "GLOBAL_HISTORY", [])
    monkeypatch.setattr(base_lm, "MAX_HISTORY_SIZE", base_lm.MAX_HISTORY_SIZE)
    facts.keep_history(1)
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


# A question answered by a response, the fields DSPy's SemanticF1 reads.
RESPONDING: dict[str, JsonValue] = {
    "kind": "predict",
    "fields": [{"name": "question", "role": "input"}, {"name": "response", "role": "output"}],
}
JUDGED: dict[str, str] = {"response": "Paris", "reasoning": "Both name Paris.", "recall": "1.0", "precision": "0.5"}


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


def test_an_evaluate_with_dspys_own_metric_asks_ruby_nothing_and_names_the_judges_calls_apart(
    peer: Peer,
    running: Start,
) -> None:
    """SemanticF1 runs in Python: the program's calls go by its component, the judge's by its own."""
    running(Server(peer.channel, hosting=hosting(Engine(answers=JUDGED))))

    devset: list[JsonValue] = [
        {"record": {"question": "Capital of France?", "response": "Paris"}, "input_keys": ["question"]},
    ]
    reply = peer.ask(
        evaluate(9, program=RESPONDING, devset=devset, metric={"name": "semantic_f1"}, component="answer"),
    )

    assert reply == Evaluated(
        id=9,
        score=66.67,
        results=[Result(prediction={"response": "Paris"}, score=Score(prediction={"score": 2 / 3}))],
    )
    assert [call.component for call in peer.calls(9)] == ["answer", "SemanticF1.module.predict"]


def test_a_measure_calls_dspys_own_metric_once_its_judges_calls_named_apart(peer: Peer, running: Start) -> None:
    """A metric called on its own gives its score, and its judge's call goes by the metric's own component."""
    running(Server(peer.channel, hosting=hosting(Engine(answers=JUDGED))))

    measure: dict[str, JsonValue] = {
        "id": 10,
        "kind": "measure",
        "metric": {"name": "semantic_f1"},
        "example": {"record": {"question": "Capital of France?", "response": "Paris"}},
        "prediction": {"response": "Paris"},
        "lm": {"host": "standin"},
        "adapter": {"kind": "chat", "options": {}},
    }
    exact: dict[str, JsonValue] = {
        **measure,
        "id": 11,
        "metric": {"name": "answer_exact_match", "frac": 0.5},
        "example": {"record": {"answer": "Paris"}},
        "prediction": {"answer": "Paris"},
    }

    assert peer.ask(measure) == Measured(id=10, score=Score(prediction={"score": 2 / 3}))
    assert [call.component for call in peer.calls(10)] == ["SemanticF1.module.predict"]
    assert peer.ask(exact) == Measured(id=11, score=Score(value=True))


def test_a_cancel_while_a_call_waits_for_a_permit_sends_no_model_call(peer: Peer, running: Start) -> None:
    """In attach mode a call that waited for a permit while its request was cancelled is refused, never sent."""
    gate = threading.Event()
    engine = Engine(gate=gate, answers={"answer": "Paris"})

    # One permit for the evaluate's two workers: the first call holds it, the second waits for it.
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
