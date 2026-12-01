# DSPy's datasets package: its Dataset, the datasets ruby-on-dspy loads by name, and its DataLoader.

from collections.abc import Mapping

from dspy import Example, Prediction

class Dataset:
    def __init__(
        self,
        train_seed: int = 0,
        train_size: int | None = None,
        eval_seed: int = 0,
        dev_size: int | None = None,
        test_size: int | None = None,
        input_keys: list[str] | None = None,
    ) -> None: ...
    @property
    def train(self) -> list[Example]: ...
    @property
    def dev(self) -> list[Example]: ...
    @property
    def test(self) -> list[Example]: ...

class HotPotQA(Dataset):
    def __init__(
        self,
        *args: object,
        only_hard_examples: bool = True,
        keep_details: bool | str = "dev_titles",
        unofficial_dev: bool = True,
        **kwargs: object,
    ) -> None: ...

class Colors(Dataset):
    def __init__(self, sort_by_suffix: bool = True, *args: object, **kwargs: object) -> None: ...

class MATH:
    train: list[Example]
    dev: list[Example]
    test: list[Example]
    def __init__(self, subset: str) -> None: ...
    def metric(self, example: Example, pred: Prediction, trace: object = None) -> bool: ...

class DataLoader(Dataset):
    def __init__(self) -> None: ...
    def from_huggingface(
        self,
        dataset_name: str,
        *args: object,
        input_keys: tuple[str, ...] = (),
        fields: tuple[str, ...] | None = None,
        **kwargs: object,
    ) -> Mapping[str, list[Example]] | list[Example]: ...
    def from_csv(
        self,
        file_path: str,
        fields: list[str] | None = None,
        input_keys: tuple[str, ...] = (),
    ) -> list[Example]: ...
    def from_json(
        self,
        file_path: str,
        fields: list[str] | None = None,
        input_keys: tuple[str, ...] = (),
    ) -> list[Example]: ...
    def from_parquet(
        self,
        file_path: str,
        fields: list[str] | None = None,
        input_keys: tuple[str, ...] = (),
    ) -> list[Example]: ...
    def sample(self, dataset: list[Example], n: int, *args: object, **kwargs: object) -> list[Example]: ...
    def train_test_split(
        self,
        dataset: list[Example],
        train_size: float = 0.75,
        test_size: float | None = None,
        random_state: int | None = None,
    ) -> Mapping[str, list[Example]]: ...
