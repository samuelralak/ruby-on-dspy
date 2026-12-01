# GSM8K, which ruby-on-dspy loads by name, and its metric, which ruby-on-dspy runs in Python by name.

from dspy import Example, Prediction

class GSM8K:
    train: list[Example]
    dev: list[Example]
    test: list[Example]
    def __init__(self) -> None: ...

def gsm8k_metric(gold: Example, pred: Prediction, trace: object = None) -> bool: ...
