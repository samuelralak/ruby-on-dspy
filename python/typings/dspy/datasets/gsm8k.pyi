# GSM8K, which dspy-rb loads by name, and its metric, which dspy-rb runs in Python by name.

from dspy import Example, Prediction

class GSM8K:
    train: list[Example]
    dev: list[Example]
    test: list[Example]
    def __init__(self) -> None: ...

def gsm8k_metric(gold: Example, pred: Prediction, trace: object = None) -> bool: ...
