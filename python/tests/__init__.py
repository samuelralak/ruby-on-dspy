"""The Python side's tests: the server, the wire, the channel, building, facts and the spawned entry."""

import atexit
import os
import shutil
import tempfile

# DSPy opens its disk cache as it is imported (dspy/utils/caching.py:5-16), so the tests name one of their own, which
# each Python they start inherits, before any test imports DSPy.
os.environ["DSPY_CACHEDIR"] = tempfile.mkdtemp(prefix="dspy-rb-tests-")

atexit.register(shutil.rmtree, os.environ["DSPY_CACHEDIR"], ignore_errors=True)
