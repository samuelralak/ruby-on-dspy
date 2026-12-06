"""DSPy's media values, each made by the constructor Ruby names, as a Python user calls it."""

import base64

import dspy
import numpy as np

from dspy_rb.wire.shapes import Made, Make


def made(request: Make) -> Made:
    """Make the value by DSPy's own constructor, and give its fields as DSPy dumps them to be validated back."""
    # The type and the constructor are enums on the wire, so neither reaches past DSPy's own three and theirs.
    kind = getattr(dspy, request.type)
    constructor = kind if request.constructor == "new" else getattr(kind, request.constructor)
    value = constructor(*_given(request), **request.options)

    return Made(id=request.id, fields=value.model_dump(mode="json", round_trip=True))


# The one argument Ruby gave, in the form DSPy takes it: samples as numpy reads Ruby's bytes, frames as rows.
def _given(request: Make) -> list[object]:
    if request.bytes is None:
        return [each for each in (request.text, request.path) if each is not None]

    raw = base64.b64decode(request.bytes)
    samples = request.samples

    return [raw if samples is None else np.frombuffer(raw, dtype=samples.dtype).reshape(-1, samples.channels)]
