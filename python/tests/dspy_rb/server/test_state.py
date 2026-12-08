"""A program's state read back, compiled or loaded: demos as Examples, text only when changed, the mark, refusals."""

import dataclasses
import re
from collections.abc import Callable
from pathlib import Path

import dspy
import pytest

from dspy_rb.server import build, conversion, state
from dspy_rb.server.ruby import Ruby
from dspy_rb.wire.lines import RefusedError
from dspy_rb.wire.shapes import (
    LM,
    DummyLM,
    Example,
    Field,
    JsonValue,
    LoadState,
    Part,
    Predictor,
    PredictorState,
    ProgramState,
    RubyProgram,
    SaveState,
    StateLoaded,
    Values,
)
from tests.support.programs import QA, part

QUERY = part("query", "predict")
ANSWER = Part(path="answer", predictor=Predictor(kind="chain_of_thought", fields=QA, instructions="Answer briefly."))
PROGRAM = RubyProgram(ruby="TwoStep", parts=[QUERY, ANSWER])
DEMO = dspy.Example(question="What is 2+2?", answer="4").with_inputs("question")


def leaves(program: dspy.Module) -> dict[str, dspy.Predict]:
    """Give each predictor DSPy's optimizers see, by name."""
    return dict(program.named_predictors())


def test_each_predictor_reads_back_by_name_its_demos_as_examples_and_its_text_only_when_changed(ruby: Ruby) -> None:
    result = build.program(PROGRAM, ruby, lms=None)
    taught = leaves(result)

    taught["query"].demos = [DEMO]
    taught["answer.predict"].signature = taught["answer.predict"].signature.with_instructions("New.")

    assert state.read(result, PROGRAM, ruby, "compiled") == ProgramState(
        predictors=[
            PredictorState(name="query", demos=[conversion.wire_example(DEMO)]),
            PredictorState(name="answer.predict", instructions="New.", demos=[]),
        ],
        compiled=False,
    )


def test_decisions_read_back_only_when_changed_one_dropped_as_null_and_a_load_holding_them_fits(
    ruby: Ruby,
    tmp_path: Path,
) -> None:
    fields = [
        Field(name="ticket", role="input"),
        Field(name="urgent", role="output", type="bool", desc="Down?"),
        Field(name="paid", role="output", type="bool", desc="Paid?"),
    ]
    paid: Values = {"threshold": 0.6}
    described = Predictor(kind="predict", fields=fields, decisions={"urgent": {"threshold": 0.5}, "paid": paid})
    built = build.predictor(described, ruby, lms=None)
    given: list[dict[str, object]] = [
        {"urgent": {"threshold": 0.5}, "paid": paid},
        {"urgent": {"instructions": "Is it?"}, "paid": paid},
        {},
    ]
    read: list[Values | None] = []

    for each in given:
        built.leaf.fields = each
        read.append(state.read(built.module, described, ruby, "compiled").predictors[0].decisions)

    built.leaf.fields = {"urgent": {"threshold": 0.8}}
    built.module.save(str(tmp_path / "triage.json"))
    unheld = dataclasses.replace(described, decisions=None)
    loaded = state.loaded(LoadState(id=1, program=unheld, source=str(tmp_path / "triage.json")), ruby)

    assert read == [None, {"urgent": {"instructions": "Is it?"}}, {"urgent": None, "paid": None}]
    assert loaded.state.predictors[0].decisions == {"urgent": {"threshold": 0.8}}


def test_a_lone_predictor_reads_back_by_dspys_name_marked_as_dspy_marked_it(ruby: Ruby) -> None:
    described = Predictor(kind="chain_of_thought", fields=QA)
    result = build.program(described, ruby, lms=None)

    result._compiled = True  # noqa: SLF001 - as an optimizer marks what it gives.

    assert state.read(result, described, ruby, "compiled") == ProgramState(
        predictors=[PredictorState(name="predict", demos=[])],
        compiled=True,
    )


def test_a_demo_the_wire_reshapes_is_no_difference(ruby: Ruby) -> None:
    demo = dspy.Example(question="q", answer="a", titles={"Zeta", "Alpha"}, pair=("x", 1), scores={1: 0.5})
    result = build.program(PROGRAM, ruby, lms=None)

    leaves(result)["query"].demos = [demo]

    [read, _] = state.read(result, PROGRAM, ruby, "compiled").predictors

    assert read.demos[0].record == {
        "question": "q",
        "answer": "a",
        "titles": ["Alpha", "Zeta"],
        "pair": ["x", 1],
        "scores": {"1": 0.5},
    }


def _traces(leaf: dspy.Predict) -> None:
    setattr(leaf, "traces", [{"question": "?"}])  # noqa: B010 - nor its traces.


def _train(leaf: dspy.Predict) -> None:
    setattr(leaf, "train", [{"question": "?"}])  # noqa: B010 - nor its train.


def _prefix(leaf: dspy.Predict) -> None:
    leaf.signature = leaf.signature.with_updated_fields("answer", prefix="Reply:")


def _description(leaf: dspy.Predict) -> None:
    leaf.signature = leaf.signature.with_updated_fields("question", desc="What was asked.")


@pytest.mark.parametrize(
    ("change", "where"),
    [
        (_traces, "query's traces"),
        (_train, "query's train"),
        (_prefix, "query's signature.fields[1].prefix"),
        (_description, "query's signature.fields[0].description"),
    ],
)
def test_state_a_ruby_program_cannot_hold_is_refused_naming_the_predictor_and_the_key(
    ruby: Ruby,
    change: Callable[[dspy.Predict], None],
    where: str,
) -> None:
    result = build.program(PROGRAM, ruby, lms=None)

    change(leaves(result)["query"])

    with pytest.raises(state.UnfitError, match=f"^a Ruby program cannot hold the compiled {re.escape(where)}$"):
        state.read(result, PROGRAM, ruby, "compiled")


def test_a_predictor_ruby_does_not_hold_is_refused_by_its_name(ruby: Ruby) -> None:
    result = build.program(PROGRAM, ruby, lms=None)

    setattr(result, "extra", dspy.Predict("question -> answer"))  # noqa: B010 - as an optimizer might add one.

    with pytest.raises(state.UnfitError, match=r"^a Ruby program cannot hold the compiled extra$"):
        state.read(result, PROGRAM, ruby, "compiled")


class _TwoStep(dspy.Module):
    """PROGRAM as a Python user writes it, its query taught a demo."""

    def __init__(self) -> None:
        """Make the query, with its demo, and the answer, with its text."""
        super().__init__()
        self.query = dspy.Predict("question -> answer")
        self.query.demos = [DEMO]
        self.answer = dspy.ChainOfThought(dspy.make_signature("question -> answer", "Answer briefly."))


def test_a_save_writes_dspys_own_file_and_a_load_reads_its_dict_demos_back_without_input_keys(
    ruby: Ruby,
    tmp_path: Path,
) -> None:
    saved, by_hand = tmp_path / "saved.json", tmp_path / "by_hand.json"
    taught = Part(path="query", predictor=Predictor(kind="predict", fields=QA, demos=[conversion.wire_example(DEMO)]))

    state.saved(SaveState(id=1, program=RubyProgram(ruby="TwoStep", parts=[taught, ANSWER]), path=str(saved)), ruby)
    _TwoStep().save(str(by_hand))

    assert saved.read_bytes() == by_hand.read_bytes()
    assert state.loaded(LoadState(id=2, program=PROGRAM, source=str(saved)), ruby) == StateLoaded(
        id=2,
        state=ProgramState(
            predictors=[
                PredictorState(name="query", demos=[Example(record={"question": "What is 2+2?", "answer": "4"})]),
                PredictorState(name="answer.predict", demos=[]),
            ],
            compiled=False,
        ),
    )


def test_a_load_reads_back_each_medium_a_save_wrote_in_any_field_any_other_text_kept(
    ruby: Ruby,
    tmp_path: Path,
) -> None:
    path, photo = tmp_path / "viewed.json", dspy.Image("https://example.com/a.png")
    taking = {
        "photo": "dspy.Image",
        "history": "dspy.History",
        "note": None,
        "clip": "dspy.Audio",
        "papers": "list[dspy.File]",
    }
    described = Predictor(kind="predict", fields=[*(Field(name=n, role="input", type=t) for n, t in taking.items())])
    built = build.predictor(described, ruby, lms=None)
    text = str(photo)
    paper = dspy.File(file_id="file-1")
    malformed = [text.replace('"type": "image", ', ""), text.replace('"https://example.com/a.png"', "1")]
    unread = [f"See {text}", text.replace('"url"', '"path"'), text.replace("https:", "ftp:"), *malformed]

    # Any field takes any medium: a text field, `note`, one the signature lacks, `other`, and a file in `photo`.
    built.leaf.demos = [
        dspy.Example(
            photo=photo,
            history=dspy.History(messages=[{"photo": photo, "paper": paper}]),
            note=text,
            clip=dspy.Audio("data:audio/wav;base64,UklG"),
            papers=[paper],
            other=paper,
        ),
        dspy.Example(photo=paper),
        *(dspy.Example(photo=each, note=each, other=each) for each in unread),
    ]
    built.module.save(str(path))

    [read] = state.loaded(LoadState(id=1, program=described, source=str(path)), ruby).state.predictors

    assert [[(each.path, each.type) for each in demo.typed or []] for demo in read.demos] == [
        [
            (["photo"], "Image"),
            (["history", "messages", 0, "photo"], "Image"),
            (["history", "messages", 0, "paper"], "File"),
            (["note"], "Image"),
            (["clip"], "Audio"),
            (["papers", 0], "File"),
            (["other"], "File"),
        ],
        [(["photo"], "File")],
        *([] for _ in unread),
    ]
    assert [[demo.record[key] for key in ("photo", "note", "other")] for demo in read.demos[2:]] == [
        [each] * 3 for each in unread
    ]


def test_a_compile_reads_no_media_back_from_a_demos_text(ruby: Ruby) -> None:
    described = Predictor(kind="predict", fields=[Field(name="photo", role="input", type="dspy.Image")])
    built = build.predictor(described, ruby, lms=None)

    # A dict demo, as Optuna's compile gives one (teleprompt/teleprompt_optuna.py:55).
    built.leaf.demos = [{"photo": str(dspy.Image("https://example.com/a.png"))}]

    [read] = state.read(built.module, described, ruby, "compiled").predictors

    assert read.demos[0].typed is None


@pytest.fixture
def lm_file(tmp_path: Path) -> Path:
    path, program = tmp_path / "program.json", _TwoStep()

    program.query.lm = dspy.LM("openai/gpt-4.1-mini", api_base="http://elsewhere")
    program.save(str(path))

    return path


def test_a_loaded_file_a_ruby_program_cannot_hold_is_refused_as_loaded(ruby: Ruby, tmp_path: Path) -> None:
    path, program = tmp_path / "program.json", _TwoStep()

    _traces(program.query)
    program.save(str(path))

    with pytest.raises(state.UnfitError, match=r"^a Ruby program cannot hold the loaded query's traces$"):
        state.loaded(LoadState(id=1, program=PROGRAM, source=str(path)), ruby)


def test_an_lm_reads_back_as_ruby_described_it_where_unchanged_else_as_dspys_state_its_host_dropped(
    ruby: Ruby,
    lm_file: Path,
) -> None:
    dummy = DummyLM(answers=[{"answer": "4"}])
    held = Predictor(kind="predict", fields=QA, lm=dummy)
    loaded = state.loaded(LoadState(id=1, program=PROGRAM, source=str(lm_file)), ruby).state.predictors[0].lm
    dumped = dspy.LM("openai/gpt-4.1-mini").dump_state()
    options = {key: value for key, value in dumped.items() if key not in {"model", "_dspy_lm_class"}}

    # A DummyLM, which DSPy can't dump, compared by the description it was built from.
    assert state.read(build.program(held, ruby, lms=None), held, ruby, "compiled").predictors[0].lm == dummy
    assert loaded == LM(model="openai/gpt-4.1-mini", options=options)


@pytest.mark.parametrize(
    ("held", "value"),
    [
        ("api_key", '"placeholder-secret"'),
        ("aws_secret_access_key", '"placeholder-secret"'),
        ("extra_headers", '{"Authorization": "Bearer placeholder-secret"}'),
        ("extra_headers", '{"x-api-key": "placeholder-secret"}'),
        ("extra_headers", '{"Helicone-Auth": "Bearer placeholder-secret"}'),
    ],
)
def test_a_loaded_lm_holding_a_key_is_refused_naming_its_step_and_option(
    ruby: Ruby,
    lm_file: Path,
    held: str,
    value: str,
) -> None:
    model = '"model": "openai/gpt-4.1-mini"'

    lm_file.write_text(lm_file.read_text().replace(model, f'"{held}": {value}, {model}'))

    with pytest.raises(RefusedError, match=rf"^the LM loaded for query holds {held}, which is refused: ") as refused:
        state.loaded(LoadState(id=1, program=PROGRAM, source=str(lm_file)), ruby)

    assert "placeholder" not in str(refused.value)


@pytest.mark.parametrize(
    ("held", "value"),
    [
        ("aws_secret_access_key", "placeholder-secret"),
        ("extra_headers", {"Authorization": "Bearer placeholder-secret"}),
        ("headers", {"Authorization": "Bearer placeholder-secret"}),
        ("extra_query", {"api-version": "2024-10-21", "key": "placeholder-secret"}),
        ("api_base", "https://user:placeholder-secret@gateway.invalid/v1"),
    ],
)
def test_a_save_refuses_a_steps_lm_holding_a_key_naming_the_step_and_option_and_writes_nothing(
    ruby: Ruby,
    tmp_path: Path,
    held: str,
    value: JsonValue,
) -> None:
    path = tmp_path / "saved.json"
    keyed = Part(path="query", predictor=Predictor(kind="predict", fields=QA, lm=LM(model="m", options={held: value})))
    request = SaveState(id=1, program=RubyProgram(ruby="TwoStep", parts=[keyed, ANSWER]), path=str(path))

    with pytest.raises(
        RefusedError,
        match=rf"^query's LM holds {held}, which save would write to the file: ",
    ) as refused:
        state.saved(request, ruby)

    assert ["placeholder" in str(refused.value), path.exists()] == [False, False]


def test_a_steps_lm_holding_no_key_saves_and_loads_its_template_tokens_schema_and_plain_header(
    ruby: Ruby,
    tmp_path: Path,
) -> None:
    path = tmp_path / "saved.json"
    schema: JsonValue = {"type": "json_schema", "json_schema": {"schema": {"properties": {"password": {}}}}}
    options: Values = {
        "eos_token": "</s>",
        "bos_token": "<s>",
        "response_format": schema,
        "extra_headers": {"anthropic-beta": "files-api-2025-04-14"},
        "extra_query": {"api-version": "2024-10-21"},
    }
    held = Part(path="query", predictor=Predictor(kind="predict", fields=QA, lm=LM(model="m", options=options)))

    state.saved(SaveState(id=1, program=RubyProgram(ruby="TwoStep", parts=[held, ANSWER]), path=str(path)), ruby)
    loaded = state.loaded(LoadState(id=2, program=PROGRAM, source=str(path)), ruby).state.predictors[0].lm

    assert isinstance(loaded, LM)
    assert {name: loaded.options.get(name) for name in options} == options


def test_a_compiles_own_lm_holding_a_key_reads_back_as_ruby_described_it(ruby: Ruby) -> None:
    keyed = Predictor(kind="predict", fields=QA, lm=LM(model="m", options={"aws_secret_access_key": "placeholder"}))

    assert state.read(build.program(keyed, ruby, lms=None), keyed, ruby, "compiled").predictors[0].lm == keyed.lm


def test_a_load_reads_no_pickle_as_dspys_default_refuses_one(ruby: Ruby, tmp_path: Path) -> None:
    # DSPy unpickles a file only given allow_pickle=True (dspy/primitives/base_module.py:251, 268-272).
    with pytest.raises(ValueError, match=r"^Loading \.pkl files can run arbitrary code"):
        state.loaded(LoadState(id=1, program=PROGRAM, source=str(tmp_path / "program.pkl")), ruby)


def test_a_load_imports_no_lm_class_a_file_names_as_dspys_default_refuses_one(ruby: Ruby, lm_file: Path) -> None:
    lm_file.write_text(lm_file.read_text().replace('"dspy.clients.lm.LM"', '"nowhere.LM"'))

    # DSPy imports a file's LM class only given allow_unsafe_lm_state=True (dspy/clients/base_lm.py:286-299).
    with pytest.raises(ValueError, match=r"^Refusing to import custom serialized LM class `nowhere\.LM`"):
        state.loaded(LoadState(id=1, program=PROGRAM, source=str(lm_file)), ruby)
