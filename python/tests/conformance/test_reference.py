"""The conformance reference as Ruby runs it: a script whose own helper no other `tests` package can stand in for."""

import json
import subprocess
import sys
from pathlib import Path

from tests.support.bounds import WAIT

ROOT = Path(__file__).resolve().parents[2]
REFERENCE = ROOT / "tests" / "support" / "conformance" / "reference.py"


def test_the_reference_runs_with_another_tests_package_ahead_of_the_gems_on_the_path(tmp_path: Path) -> None:
    """A `tests` package found first, as one a library ships into site-packages would be: the reference still starts."""
    shadow = tmp_path / "tests"

    shadow.mkdir()
    (shadow / "__init__.py").write_text('raise ImportError("another library\'s tests package")\n')

    # The shadow first on the path, then the reference run as a script, given the stand-in's address it reads.
    run = "import runpy, sys; sys.path.insert(0, sys.argv.pop(1)); runpy.run_path(sys.argv.pop(1), run_name='__main__')"
    standin = json.dumps({"address": "http://127.0.0.1:9", "paths": {}})
    child = subprocess.run(
        [sys.executable, "-c", run, str(tmp_path), str(REFERENCE), standin],
        cwd=ROOT,
        input="",
        capture_output=True,
        text=True,
        check=False,
        timeout=WAIT * 3,
    )

    assert (child.returncode, child.stdout) == (0, ""), child.stderr[-500:]
