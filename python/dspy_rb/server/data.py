"""DSPy's own data code, run as a Python user runs it: its datasets and DataLoader, and Python's random orders."""

import contextlib
import importlib.util
import random
import threading
from collections.abc import Callable, Generator, Mapping
from typing import Any, Final, assert_never, cast

import dspy
from dspy.datasets import MATH, Colors, DataLoader, HotPotQA
from dspy.datasets.gsm8k import GSM8K

from dspy_rb.server import conversion, facts
from dspy_rb.wire.lines import RefusedError, dump
from dspy_rb.wire.shapes import DataFile, DSPyDataset, HubDataset, Load, Loaded, Permute, Permuted, Split

# DSPy's own datasets, by Ruby's names for their classes.
DATASETS: Final[dict[str, Callable[..., object]]] = {
    "hot_pot_qa": HotPotQA,
    "gsm8k": GSM8K,
    "math": MATH,
    "colors": Colors,
}

# A dataset's splits, which DSPy reads as attributes, a Dataset's as properties that may raise
# (datasets/dataset.py:58-77).
SPLITS: Final = ("train", "dev", "test")

# Each draw's own keys beside its count, as random.Random and DSPy's DataLoader take them.
DRAWS: Final = {
    "shuffle": {"seed"},
    "sample": {"seed", "k"},
    "train_test_split": {"train_size", "test_size", "random_state"},
}

# Hugging Face's datasets, which every loader but Colors needs, comes with the data group alone.
WITHOUT_GROUP: Final = "the data group is not installed: run `dspy-rb setup --with data`"

# DSPy's DataLoader seeds and draws from Python's global random (datasets/dataloader.py:123-174), which the server's
# threads share, so the gem's own draws on it run one at a time.
GLOBAL: Final = threading.Lock()

# What DSPy's seeded split calls of the global random (datasets/dataloader.py:161-165), which other threads draw from
# too, as LiteLLM's retry backoff does (litellm/utils.py:8611).
SPLIT_CALLS: Final = ("seed", "shuffle")


def load(request: Load) -> Loaded:
    """Load as DSPy loads: a dataset's splits, each its Examples or its error, or what the DataLoader gave."""
    source = request.source

    if not (isinstance(source, DSPyDataset) and source.name == "colors"):
        need("datasets")

    match source:
        case DSPyDataset():
            return Loaded(id=request.id, splits=_splits(_dataset(source)))
        case HubDataset():
            return _given(request.id, _hub(source))
        case DataFile():
            return _given(request.id, _file(source))

    assert_never(source)


def permute(request: Permute) -> Permuted:
    """Give a count of rows' indices in Python's order, as random.Random(seed) or DSPy's DataLoader orders them."""
    given = {key for key in cast("dict[str, object]", dump(request)) if key not in {"id", "kind", "draw", "count"}}
    strays = sorted(given - DRAWS[request.draw])

    if strays:
        reason = f"a {request.draw} takes no {', '.join(strays)}"

        raise RefusedError(reason)

    indices = list(range(request.count))

    match request.draw:
        case "shuffle":
            random.Random(request.seed).shuffle(indices)  # noqa: S311 - Python's own order is the point, as a user's is.

            return Permuted(id=request.id, parts=[indices])
        case "sample":
            return Permuted(id=request.id, parts=[_sample(request, indices)])
        case "train_test_split":
            return Permuted(id=request.id, parts=_split(request, indices))

    assert_never(request.draw)


def need(module: str) -> None:
    """Refuse a request whose DSPy code imports what only the data group installs, naming the setup that adds it."""
    if importlib.util.find_spec(module) is None:
        raise RefusedError(WITHOUT_GROUP)


def _dataset(source: DSPyDataset) -> object:
    # Its options as a Python user passes them, for DSPy to check.
    options = cast("dict[str, object]", dump(source))

    del options["name"]

    return DATASETS[source.name](**options)


def _splits(dataset: object) -> list[Split]:
    splits: list[Split] = []

    for name in SPLITS:
        try:
            examples = [conversion.wire_example(each) for each in cast("list[dspy.Example]", getattr(dataset, name))]
        except Exception as error:  # noqa: BLE001 - a split DSPy cannot read is that split's error alone.
            splits.append(Split(name=name, error=facts.failure(error)))
        else:
            splits.append(Split(name=name, examples=examples))

    return splits


def _hub(source: HubDataset) -> Mapping[str, list[dspy.Example]] | list[dspy.Example]:
    # DSPy takes its fields and input keys as tuples alone (datasets/dataloader.py:25-29).
    return DataLoader().from_huggingface(
        source.dataset_name,
        *source.arguments,
        input_keys=tuple(source.input_keys or ()),
        fields=None if source.fields is None else tuple(source.fields),
        **source.options,
    )


def _file(source: DataFile) -> list[dspy.Example]:
    loader = DataLoader()
    read = {"csv": loader.from_csv, "json": loader.from_json, "parquet": loader.from_parquet}[source.format]

    return read(source.file_path, fields=source.fields, input_keys=tuple(source.input_keys or ()))


def _given(request: int, examples: Mapping[str, list[dspy.Example]] | list[dspy.Example]) -> Loaded:
    if isinstance(examples, Mapping):
        splits = [
            Split(name=name, examples=[conversion.wire_example(each) for each in split])
            for name, split in examples.items()
        ]

        return Loaded(id=request, splits=splits)

    return Loaded(id=request, examples=[conversion.wire_example(each) for each in examples])


def _sample(request: Permute, indices: list[int]) -> list[int]:
    if request.k is None:
        reason = "a sample takes k"

        raise RefusedError(reason)

    if request.seed is not None:
        return random.Random(request.seed).sample(indices, request.k)  # noqa: S311 - Python's own order is the point.

    with GLOBAL:
        return cast("list[int]", DataLoader().sample(cast("list[dspy.Example]", indices), request.k))


def _split(request: Permute, indices: list[int]) -> list[list[int]]:
    # Those given alone, so DSPy's own defaults stand for the rest.
    sizes: dict[str, Any] = {
        "train_size": request.train_size,
        "test_size": request.test_size,
        "random_state": request.random_state,
    }
    given = {key: value for key, value in sizes.items() if value is not None}
    seeded = _own_random() if request.random_state is not None else contextlib.nullcontext()

    with GLOBAL, seeded:
        split = DataLoader().train_test_split(cast("list[dspy.Example]", indices), **given)

    return [cast("list[int]", split["train"]), cast("list[int]", split["test"])]


@contextlib.contextmanager
def _own_random() -> Generator[None]:
    # This thread's calls of the split's functions go to a copy of the global random, so another thread's draws cannot
    # land between DSPy's seed and its shuffle; the global random is then left where DSPy's own calls leave it.
    own = random.Random()  # noqa: S311 - Python's own order is the point, as a user's is.
    caller = threading.get_ident()
    shared: dict[str, Callable[..., object]] = {name: getattr(random, name) for name in SPLIT_CALLS}

    own.setstate(random.getstate())

    for name, function in shared.items():
        setattr(random, name, _routed(caller, getattr(own, name), function))

    try:
        yield
    finally:
        for name, function in shared.items():
            setattr(random, name, function)

        random.setstate(own.getstate())


def _routed(caller: int, own: Callable[..., object], shared: Callable[..., object]) -> Callable[..., object]:
    def call(*args: object, **kwargs: object) -> object:
        return (own if threading.get_ident() == caller else shared)(*args, **kwargs)

    return call
