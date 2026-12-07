# DSPy's experimental optimizer, run by name and its report read, and decision types, declared from data and carried.

from typing import Any

from dspy.teleprompt import Teleprompter
from pydantic import BaseModel

class Noul(BaseModel): ...
class Score(BaseModel): ...
class Choice(BaseModel): ...

class ReAnchor(Teleprompter):
    # Its last compile's scores and fitted rows, JSON values all (teleprompt/reanchor/reanchor.py:74-78).
    report: dict[str, Any]
