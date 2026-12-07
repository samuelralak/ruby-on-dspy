# DSPy's experimental optimizer, which ruby-on-dspy runs by name and reads the report of.

from typing import Any

from dspy.teleprompt import Teleprompter

class ReAnchor(Teleprompter):
    # Its last compile's scores and fitted rows, JSON values all (teleprompt/reanchor/reanchor.py:74-78).
    report: dict[str, Any]
