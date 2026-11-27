# GSM8K's metric, which dspy-rb runs in Python by name.

from dspy import Example, Prediction

def gsm8k_metric(gold: Example, pred: Prediction, trace: object = None) -> bool: ...
