"""DSPy's media values made by the constructor Ruby names, each as a Python user's own call makes it."""

import base64
import struct

import dspy
import numpy as np

from dspy_rb.server import media
from dspy_rb.wire.shapes import Make, Samples


def test_made_reads_rubys_packed_samples_as_frames_for_dspys_own_from_array() -> None:
    request = Make(
        id=1,
        type="Audio",
        constructor="from_array",
        bytes=base64.b64encode(struct.pack("<4h", 1, 2, 3, 4)).decode(),
        samples=Samples(dtype="int16", channels=2),
        options={"sampling_rate": 8000},
    )
    expected = dspy.Audio.from_array(np.array([[1, 2], [3, 4]], dtype="int16"), 8000)

    assert media.made(request).fields == expected.model_dump(mode="json", round_trip=True)
