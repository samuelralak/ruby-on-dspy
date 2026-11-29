"""DSPy's own data code: its datasets and DataLoader as a Python user runs them, and Python's random orders."""

import dataclasses
import importlib.util
import random
import sys
import threading
from collections.abc import Mapping, Sequence
from importlib.machinery import ModuleSpec
from pathlib import Path
from typing import Literal, cast

import dspy
import pytest
from dspy.datasets import MATH, Colors, DataLoader, HotPotQA
from dspy.datasets.gsm8k import GSM8K

from dspy_rb.server import conversion, data
from dspy_rb.wire.lines import RefusedError
from dspy_rb.wire.shapes import DataFile, DSPyDataset, Example, HubDataset, Load, Loaded, Permute, Split
from tests.support.bounds import WAIT

# Small and made up, as the Ruby specs' are.
FIXTURES = Path(__file__).parents[4] / "spec" / "fixtures" / "data"

# Made-up rows in the shape each Hub dataset DSPy loads has.
GSM8K_ROWS = {
    split: [{"question": f"{split} question {n}?", "answer": f"Add one.\n#### {n}"} for n in range(count)]
    for split, count in (("train", 6), ("test", 3))
}
HOTPOT_ROWS: dict[str, list[dict[str, object]]] = {
    split: [
        {
            "id": f"{split}{n}",
            "question": f"Who wrote book {n}?",
            "answer": f"Author {n}",
            "type": "bridge",
            "level": "hard",
            "supporting_facts": {"title": [f"Book {n}", "Author"], "sent_id": [0, 1]},
            "context": {"title": [], "sentences": []},
        }
        for n in range(count)
    ]
    for split, count in (("train", 8), ("validation", 2))
}
FORMATS: list[Literal["csv", "json", "parquet"]] = ["csv", "json", "parquet"]
MATH_ROWS = {"test": [{"problem": f"What is {n} + 1?", "solution": f"It is $\\boxed{{{n + 1}}}$."} for n in range(9)]}


def hub(rows: Mapping[str, Sequence[Mapping[str, object]]]) -> object:
    """Stand in for Hugging Face's load_dataset, giving `rows` by split, as each loader DSPy runs reads them."""

    def load_dataset(*_: object, split: str | None = None, **__: object) -> object:
        return rows if split is None else rows[split]

    return load_dataset


def loaded(source: DSPyDataset | HubDataset | DataFile) -> Loaded:
    """Load `source` as Ruby asks for it."""
    return data.load(Load(id=1, source=source))


def splits(dataset: object, names: tuple[str, ...] = data.SPLITS) -> list[Split]:
    """Give DSPy's own splits of `dataset` as they cross, each read as a Python user reads it, with no uuid."""
    return [
        Split(name=name, examples=[unique(conversion.wire_example(each)) for each in getattr(dataset, name)])
        for name in names
    ]


def unique(example: Example) -> Example:
    """Drop the uuid DSPy gives each Example of a Dataset, which no two loads share."""
    return Example(record={k: v for k, v in example.record.items() if k != "dspy_uuid"}, input_keys=example.input_keys)


def without_uuids(reply: Loaded) -> list[Split]:
    """Give the reply's splits with no uuids."""
    return [
        Split(name=each.name, examples=[unique(one) for one in each.examples or []], error=each.error)
        for each in reply.splits or []
    ]


def test_gsm8k_loads_as_dspy_loads_it_every_split_by_name(monkeypatch: pytest.MonkeyPatch) -> None:
    """DSPy's GSM8K, run as a Python user runs it, every split its Examples in DSPy's order."""
    monkeypatch.setattr("datasets.load_dataset", hub(GSM8K_ROWS))

    reply = loaded(DSPyDataset(name="gsm8k"))

    assert reply.splits == splits(GSM8K())
    assert [len(each.examples or []) for each in reply.splits or []] == [6, 0, 3]


def test_hot_pot_qa_takes_dspys_options_and_its_sets_cross_sorted(monkeypatch: pytest.MonkeyPatch) -> None:
    """HotPotQA's own options and DSPy's Dataset's, as DSPy takes them; its gold titles, a set, cross sorted."""
    monkeypatch.setattr("datasets.load_dataset", hub(HOTPOT_ROWS))

    asked = DSPyDataset(name="hot_pot_qa", train_seed=1, train_size=3, eval_seed=2023, dev_size=2, test_size=1)
    reply = loaded(dataclasses.replace(asked, input_keys=["question"]))
    dspys = HotPotQA(train_seed=1, train_size=3, eval_seed=2023, dev_size=2, test_size=1, input_keys=["question"])
    dev = (without_uuids(reply)[1].examples or [])[0]
    titles = dev.record["gold_titles"]

    assert without_uuids(reply) == splits(dspys)
    assert [len(each.examples or []) for each in reply.splits or []] == [3, 2, 1]
    assert isinstance(titles, list)
    assert (titles == sorted(map(str, titles)), dev.record["dspy_split"], dev.input_keys) == (True, "dev", ["question"])


def test_math_takes_its_subset_and_colors_needs_no_download(monkeypatch: pytest.MonkeyPatch) -> None:
    """MATH's subset as DSPy takes it; Colors is DSPy's own list, and its test split, which it lacks, is its error."""
    monkeypatch.setattr("datasets.load_dataset", hub(MATH_ROWS))

    colors = loaded(DSPyDataset(name="colors", sort_by_suffix=False, train_size=4))
    test = (colors.splits or [])[2]

    assert loaded(DSPyDataset(name="math", subset="algebra")).splits == splits(MATH("algebra"))
    assert without_uuids(colors)[:2] == splits(Colors(sort_by_suffix=False, train_size=4), ("train", "dev"))
    assert (test.examples, test.error and test.error.ancestry[0]) == (None, "AttributeError")


def test_a_split_dspy_cannot_read_is_its_error_and_the_others_load() -> None:
    """HotPotQA with no unofficial dev raises reading dev, its error alone; train keeps three quarters of the rows."""
    with pytest.MonkeyPatch.context() as patched:
        patched.setattr("datasets.load_dataset", hub(HOTPOT_ROWS))

        reply = loaded(DSPyDataset(name="hot_pot_qa", unofficial_dev=False))

    train, dev, test = reply.splits or []

    assert (len(train.examples or []), dev.examples, len(test.examples or [])) == (6, None, 2)
    assert dev.error is not None
    assert dev.error.ancestry[0] == "TypeError"


@pytest.mark.parametrize("kind", FORMATS)
def test_a_file_loads_as_dspys_data_loader_reads_it(kind: Literal["csv", "json", "parquet"]) -> None:
    """DSPy's from_csv, from_json and from_parquet, with the fields and input keys given."""
    path = str(FIXTURES / f"tickets.{kind}")
    reply = loaded(DataFile(format=kind, file_path=path, fields=["ticket", "priority"], input_keys=["ticket"]))
    reader = {"csv": DataLoader().from_csv, "json": DataLoader().from_json, "parquet": DataLoader().from_parquet}[kind]
    examples = reader(path, fields=["ticket", "priority"], input_keys=("ticket",))

    assert reply.examples == [conversion.wire_example(each) for each in examples]
    assert (reply.examples or [])[0] == Example(
        record={"ticket": "The export button crashes the app.", "priority": 2},
        input_keys=["ticket"],
    )


def test_a_hub_dataset_loads_by_split_or_as_one_list_when_one_is_named() -> None:
    """DSPy's from_huggingface: every split by name, or the one named as a list, its fields and input keys as given."""
    folder = str(FIXTURES / "hub")
    every = loaded(HubDataset(dataset_name=folder, arguments=[], options={}, input_keys=["text"]))
    named = loaded(HubDataset(dataset_name=folder, arguments=[], options={"split": "test"}, fields=["text"]))

    by_split = DataLoader().from_huggingface(folder, input_keys=("text",))

    assert isinstance(by_split, dict)
    assert [(each.name, len(each.examples or [])) for each in every.splits or []] == [("train", 2), ("test", 1)]
    assert (every.splits or [])[0].examples == [conversion.wire_example(each) for each in by_split["train"]]
    assert named.examples == [Example(record={"text": "Can I change my PIN?"}, input_keys=[])]


def test_a_loader_that_needs_the_data_group_is_refused_without_it(monkeypatch: pytest.MonkeyPatch) -> None:
    """Every loader but Colors needs Hugging Face's datasets, which only the data group installs."""
    found = importlib.util.find_spec

    def missing(name: str, package: str | None = None) -> ModuleSpec | None:
        return None if name == "datasets" else found(name, package)

    monkeypatch.setattr(importlib.util, "find_spec", missing)

    with pytest.raises(RefusedError, match=r"^the data group is not installed: run `dspy-rb setup --with data`$"):
        loaded(DSPyDataset(name="gsm8k"))

    assert len((loaded(DSPyDataset(name="colors")).splits or [])[0].examples or []) > 0


# Rows as DSPy's DataLoader takes them, each its index.
ROWS = [dspy.Example(n=n) for n in range(20)]


def permuted(request: Permute) -> list[list[int]]:
    """Give the order Python gives ROWS' indices, as `request` asks."""
    return data.permute(request).parts


def indices(rows: list[dspy.Example]) -> list[int]:
    """Give each row's index."""
    return [int(each.n) for each in rows]


def test_a_shuffle_and_a_sample_are_random_randoms_own() -> None:
    """random.Random(seed)'s shuffle and sample, each from a fresh Random, on the rows' indices."""
    shuffled = ROWS.copy()

    random.Random(7).shuffle(shuffled)  # noqa: S311 - Python's own order is what is compared.

    assert permuted(Permute(id=1, draw="shuffle", count=len(ROWS), seed=7)) == [indices(shuffled)]
    assert permuted(Permute(id=1, draw="sample", count=len(ROWS), seed=7, k=5)) == [
        indices(random.Random(7).sample(ROWS, 5)),  # noqa: S311 - as above.
    ]
    assert permuted(Permute(id=1, draw="shuffle", count=len(ROWS), seed=7)) == permuted(
        Permute(id=1, draw="shuffle", count=len(ROWS), seed=7),
    )
    assert permuted(Permute(id=1, draw="shuffle", count=len(ROWS), seed=8)) != [indices(shuffled)]


def test_the_data_loaders_draws_are_dspys_own_on_the_global_random() -> None:
    """DSPy's train_test_split, seeded by its random_state, and its sample, drawn from Python's global random."""
    split = DataLoader().train_test_split(ROWS, train_size=0.75, random_state=3)

    assert permuted(Permute(id=1, draw="train_test_split", count=len(ROWS), train_size=0.75, random_state=3)) == [
        indices(split["train"]),
        indices(split["test"]),
    ]
    assert [
        len(part)
        for part in permuted(Permute(id=1, draw="train_test_split", count=len(ROWS), train_size=5, test_size=2))
    ] == [5, 2]

    random.seed(11)
    drawn = DataLoader().sample(ROWS, 4)

    random.seed(11)

    assert permuted(Permute(id=1, draw="sample", count=len(ROWS), k=4)) == [indices(drawn)]


def test_the_global_random_is_held_while_dspy_seeds_and_draws(monkeypatch: pytest.MonkeyPatch) -> None:
    """The server's threads share Python's global random, so DSPy's seed and the draw after it run together."""
    held: list[bool] = []

    def splitting(self: DataLoader, dataset: list[dspy.Example], **_: object) -> dict[str, list[dspy.Example]]:
        del self
        held.append(data.GLOBAL.locked())

        return {"train": dataset, "test": []}

    monkeypatch.setattr(DataLoader, "train_test_split", splitting)

    permuted(Permute(id=1, draw="train_test_split", count=len(ROWS), random_state=0))

    assert held == [True]


def test_a_split_given_no_size_takes_dspys_own_default() -> None:
    """A size left out is DSPy's default, three quarters of the rows to train, never a None, which DSPy refuses."""
    split = DataLoader().train_test_split(ROWS, random_state=3)

    assert permuted(Permute(id=1, draw="train_test_split", count=len(ROWS), random_state=3)) == [
        indices(split["train"]),
        indices(split["test"]),
    ]


# LiteLLM's retry backoff draws from the global random as a call retries (litellm/utils.py:8611); a host's thread may
# shuffle on it too, which only the split's own thread is routed away from.
def test_a_seeded_draw_is_dspys_alone_while_other_threads_draw_from_the_global_random() -> None:
    """Each seeded draw is DSPy's alone while another thread draws and shuffles; the global random is left as DSPy's."""
    count = 10_000
    functions = (random.seed, random.shuffle)
    alone = DataLoader().train_test_split(cast("list[dspy.Example]", list(range(count))), random_state=0)
    after = random.random()  # noqa: S311 - Python's own order is what is compared.
    shuffled = list(range(count))

    random.Random(5).shuffle(shuffled)  # noqa: S311 - Python's own order is what is compared.

    seeded = [
        Permute(id=1, draw="train_test_split", count=count, random_state=0),
        Permute(id=1, draw="shuffle", count=count, seed=5),
        Permute(id=1, draw="sample", count=count, seed=5, k=100),
    ]
    sampled = random.Random(5).sample(list(range(count)), 100)  # noqa: S311 - as above.
    dspys = [[cast("list[int]", alone["train"]), cast("list[int]", alone["test"])], [shuffled], [sampled]]
    stop = threading.Event()

    def drawing() -> None:
        rows = list(range(100))

        while not stop.is_set():
            random.random()  # noqa: S311 - a draw as LiteLLM's backoff makes one.
            random.shuffle(rows)

    # Switched often, so the drawing thread runs within each draw.
    switching = sys.getswitchinterval()
    thread = threading.Thread(target=drawing, daemon=True)

    sys.setswitchinterval(1e-5)
    thread.start()

    try:
        raced = [permuted(each) for each in seeded for _ in range(3)]
    finally:
        stop.set()
        thread.join(WAIT)
        sys.setswitchinterval(switching)

    assert raced == [each for each in dspys for _ in range(3)]

    permuted(seeded[0])

    assert random.random() == after  # noqa: S311 - as above.
    assert (random.seed, random.shuffle) == functions


# DSPy refuses this size after it seeds and shuffles (datasets/dataloader.py:161-176).
def test_a_seeded_split_dspy_refuses_puts_back_every_random_function_and_dspys_state() -> None:
    """DSPy's error stands, and random's functions and state are as DSPy's own split leaves them."""
    functions = _functions()
    refused = Permute(id=1, draw="train_test_split", count=len(ROWS), train_size=2.5, random_state=3)

    with pytest.raises(ValueError, match=r"^Invalid `train_size`"):
        DataLoader().train_test_split(ROWS, train_size=2.5, random_state=3)

    after = random.getstate()

    random.seed(11)

    with pytest.raises(ValueError, match=r"^Invalid `train_size`"):
        permuted(refused)

    assert random.getstate() == after
    assert _functions() == functions


def _functions() -> dict[str, object]:
    return {name: value for name, value in vars(random).items() if callable(value)}


def test_a_key_a_draw_does_not_take_is_refused() -> None:
    """A shuffle takes its seed alone, a split its sizes and random_state: any other key is refused, never dropped."""
    with pytest.raises(RefusedError, match=r"^a shuffle takes no k$"):
        permuted(Permute(id=1, draw="shuffle", count=len(ROWS), seed=1, k=2))

    with pytest.raises(RefusedError, match=r"^a train_test_split takes no seed$"):
        permuted(Permute(id=1, draw="train_test_split", count=len(ROWS), seed=1))
