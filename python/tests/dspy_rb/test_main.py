"""The spawned entry: LiteLLM's variables, a real child on fds 3 and 4, and how it ends."""

import json
import logging
import os
import select
import socket
import subprocess
import sys
import time
from collections.abc import Iterator
from dataclasses import KW_ONLY, dataclass
from pathlib import Path
from typing import IO

import dspy
import pytest
from dspy.clients import DISK_CACHE_DIR, base_lm

import dspy_rb.__main__ as entry
from dspy_rb.wire import lines
from dspy_rb.wire.channel import Channel
from dspy_rb.wire.shapes import Described, Welcome
from tests.support.bounds import WAIT

ROOT = Path(__file__).resolve().parents[2]
PREDICTOR = {"kind": "predict", "fields": [{"name": "q", "role": "input"}, {"name": "a", "role": "output"}]}
PAST_A_PIPE = 100_000
THREADS = 3

# Seconds within which a child counts as ending at once.
AT_ONCE = 5


@dataclass
class Child:
    """A spawned Python child and Ruby's two ends of its pipes."""

    process: subprocess.Popen[bytes]
    requests: IO[str]
    replies: IO[str]

    def send(self, request: dict[str, object]) -> None:
        """Write one request line."""
        self.requests.write(json.dumps(request) + "\n")
        self.requests.flush()

    def line(self, seconds: float = WAIT) -> str:
        """Read the child's next line; a test fails rather than waits for good."""
        ready, _, _ = select.select([self.replies], [], [], seconds)

        if not ready:
            message = f"the child wrote no line within {seconds} s"

            raise TimeoutError(message)

        return self.replies.readline()


ESCAPING = """
import sys
from dspy_rb.server import build
from dspy_rb.__main__ import main

class Escape(BaseException):
    pass

def escape(description, ruby, *, lms):
    raise Escape("escaped")

build.predictor = escape
sys.argv = ["python -m dspy_rb", "--threads", "2"]
main()
"""


# The entry, its describes drawing a progress bar first, as DSPy's Evaluate draws one.
DRAWING = """
import sys
import tqdm
from dspy_rb.server import build
from dspy_rb.__main__ import main

built = build.predictor

def drawing(description, ruby, *, lms):
    tqdm.tqdm(total=1, disable=True).close()
    return built(description, ruby, lms=lms)

build.predictor = drawing
sys.argv = ["python -m dspy_rb", "--threads", "2"]
main()
"""


@pytest.fixture
def child() -> Iterator[Child]:
    """`python -m dspy_rb` as Ruby spawns it."""
    yield from spawned("-m", "dspy_rb", "--threads", "2")


@pytest.fixture
def escaping_child() -> Iterator[Child]:
    """Spawn the entry whose every call raises a BaseException."""
    yield from spawned("-c", ESCAPING)


@pytest.fixture
def drawing_child() -> Iterator[Child]:
    """Spawn the entry whose describes draw a progress bar."""
    yield from spawned("-c", DRAWING)


def spawned(*arguments: str) -> Iterator[Child]:
    """Spawn a Python child on fds 3 and 4, its ends left non-blocking as Ruby's IO.pipe makes them."""
    reads, requests = os.pipe()
    replies, writes = os.pipe()

    os.set_blocking(reads, False)
    os.set_blocking(writes, False)
    process = subprocess.Popen(
        ["/bin/sh", "-c", f'exec "$0" "$@" 3<&{reads} 4>&{writes}', sys.executable, *arguments],
        cwd=ROOT,
        pass_fds=(reads, writes),
        stdin=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        env={**os.environ, "OPENAI_API_KEY": "test-key"},
    )

    os.close(reads)
    os.close(writes)
    spawned = Child(process, os.fdopen(requests, "w", encoding="utf-8"), os.fdopen(replies, "r", encoding="utf-8"))

    yield spawned

    if not spawned.requests.closed:
        spawned.requests.close()

    process.wait(10)

    if process.stderr is not None:
        process.stderr.close()


def test_the_tests_and_their_children_open_dspys_disk_cache_outside_the_home_folder() -> None:
    probe = "import json, dspy; print(json.dumps(dspy.clients.DISK_CACHE_DIR))"
    child = subprocess.run([sys.executable, "-c", probe], cwd=ROOT, capture_output=True, text=True, check=True)
    caches = [Path(DISK_CACHE_DIR), Path(json.loads(child.stdout))]

    assert [each.is_relative_to(Path.home()) for each in caches] == [False, False]


def test_importing_dspy_rb_leaves_litellm_unloaded_for_main_to_set_its_variables_first() -> None:
    probe = "import sys, dspy_rb.__main__; print('litellm' in sys.modules)"

    loaded = subprocess.run([sys.executable, "-c", probe], cwd=ROOT, capture_output=True, text=True, check=True)

    assert loaded.stdout.strip() == "False"


def test_main_sets_litellms_variables_runs_the_server_and_exits_at_once(monkeypatch: pytest.MonkeyPatch) -> None:
    seen: dict[str, object] = {}

    @dataclass
    class Server:
        """A server that notes what it was given."""

        channel: object
        _: KW_ONLY
        threads: int

        def run(self) -> None:
            """Note the threads, and LiteLLM's variables as the server starts."""
            seen["threads"] = self.threads
            seen["env"] = {name: os.environ.get(name) for name in entry.LITELLM_OFFLINE}

    def exit_now(code: int) -> None:
        raise SystemExit(code)

    def no_pipes(_: type[Channel]) -> None:
        return None

    monkeypatch.setattr(entry, "Server", Server)
    monkeypatch.setattr(Channel, "spawned", classmethod(no_pipes))
    monkeypatch.setattr(os, "_exit", exit_now)
    monkeypatch.setattr(base_lm, "MAX_HISTORY_SIZE", base_lm.MAX_HISTORY_SIZE)
    monkeypatch.setattr(sys, "argv", ["python -m dspy_rb", "--threads", str(THREADS)])
    monkeypatch.setenv("LITELLM_OFFLINE_MODE", "false")
    monkeypatch.delenv("LITELLM_LOCAL_MODEL_COST_MAP", raising=False)
    monkeypatch.delenv("LITELLM_LOCAL_ANTHROPIC_BETA_HEADERS", raising=False)

    with pytest.raises(SystemExit) as exited:
        entry.main()

    assert exited.value.code == 0
    assert (seen["threads"], base_lm.MAX_HISTORY_SIZE) == (THREADS, THREADS)
    assert seen["env"] == {
        "LITELLM_OFFLINE_MODE": "false",
        "LITELLM_LOCAL_MODEL_COST_MAP": "True",
        "LITELLM_LOCAL_ANTHROPIC_BETA_HEADERS": "True",
    }


@pytest.mark.parametrize(("flag", "logged"), [("--logging", True), ("--no-logging", False)])
def test_main_applies_dspys_logging_as_ruby_passes_it(
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
    *,
    flag: str,
    logged: bool,
) -> None:
    @dataclass
    class Server:
        """A server that logs as DSPy's Evaluate does."""

        channel: object
        _: KW_ONLY
        threads: int

        def run(self) -> None:
            """Log DSPy's line."""
            logging.getLogger("dspy.evaluate.evaluate").info("Average Metric: 1 / 1")

    def exit_now(code: int) -> None:
        raise SystemExit(code)

    def no_pipes(_: type[Channel]) -> None:
        return None

    monkeypatch.setattr(entry, "Server", Server)
    monkeypatch.setattr(Channel, "spawned", classmethod(no_pipes))
    monkeypatch.setattr(os, "_exit", exit_now)
    monkeypatch.setattr(base_lm, "MAX_HISTORY_SIZE", base_lm.MAX_HISTORY_SIZE)
    monkeypatch.setattr(sys, "argv", ["python -m dspy_rb", "--threads", str(THREADS), flag])

    try:
        with pytest.raises(SystemExit):
            entry.main()
    finally:
        dspy.enable_logging()

    assert ("Average Metric: 1 / 1" in capsys.readouterr().err) == logged


def test_main_builds_dspys_cache_once_with_the_keywords_ruby_passes_and_never_unset(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    calls: list[object] = []

    # Stopped before it serves, at the history bound that follows.
    def served(_: int) -> None:
        raise SystemExit

    monkeypatch.setattr(entry, "build_cache", calls.append)
    monkeypatch.setattr(entry, "keep_history", served)

    for flags in ([], ["--cache", '{"memory_max_entries": 1000, "enable_disk_cache": false}']):
        monkeypatch.setattr(sys, "argv", ["python -m dspy_rb", "--threads", str(THREADS), *flags])

        with pytest.raises(SystemExit):
            entry.main()

    assert calls == [{"memory_max_entries": 1000, "enable_disk_cache": False}]


def test_a_cache_whose_disk_wont_open_keeps_to_memory_with_its_cap_and_dspys_warning(
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
    tmp_path: Path,
) -> None:
    # DSPy's cache, put back after and read by the module's own names, since no stub lists it.
    monkeypatch.setitem(vars(dspy), "cache", None)
    tmp_path.chmod(0o500)

    try:
        entry.build_cache({"memory_max_entries": 7, "disk_cache_dir": str(tmp_path / "answers")})
    finally:
        tmp_path.chmod(0o700)

    cache = vars(dspy)["cache"]

    assert (cache.enable_disk_cache, cache.memory_cache.maxsize) == (False, 7)
    assert any(name == "dspy.clients" and level == logging.WARNING for name, level, _ in caplog.record_tuples)
    assert "falling back to memory-only cache" in caplog.text


def test_dspys_type_mismatch_warning_shows_a_medium_by_dspys_own_repr() -> None:
    image = dspy.Image(f"data:image/png;base64,{'A' * 96}")
    warning = "Type mismatch for field '%s': the provided value is incompatible: %s."
    record = logging.LogRecord("dspy.predict.predict", logging.WARNING, __file__, 1, warning, ("photo", image), None)

    assert entry.shown(record)
    assert record.getMessage() == (
        "Type mismatch for field 'photo': the provided value is incompatible: "
        "Image(url=data:image/png;base64,<IMAGE_BASE_64_ENCODED(96)>)."
    )


def test_dspys_type_mismatch_warning_shows_long_text_by_its_start_and_length() -> None:
    photo = f"data:image/png;base64,{'A' * 4096}"
    warning = "Type mismatch for field '%s': the provided value is incompatible: %s."
    record = logging.LogRecord("dspy.predict.predict", logging.WARNING, __file__, 1, warning, ("photo", photo), None)

    assert entry.shown(record)
    assert record.getMessage() == (
        f"Type mismatch for field 'photo': the provided value is incompatible: {photo[:40]}... (4118 characters)."
    )


def test_spawned_python_waits_out_an_idle_pipe_and_writes_a_reply_past_64_kb(child: Child) -> None:
    time.sleep(1)
    child.send({"id": 1, "kind": "hello", "protocol": 1})
    assert isinstance(lines.read(child.line(), "from_python"), Welcome)

    text = "a" * PAST_A_PIPE
    predictor = {
        "kind": "predict",
        "fields": [{"name": "q", "role": "input"}, {"name": "a", "role": "output"}],
        "instructions": text,
    }

    child.send({"id": 2, "kind": "describe", "predictor": predictor})
    time.sleep(1)
    line = child.line()

    assert len(line) > PAST_A_PIPE
    assert lines.read(line, "from_python") == Described(id=2, instruction=text)


def test_spawned_python_exits_at_once_at_the_end_of_input_with_a_call_in_flight(child: Child) -> None:
    silent = socket.create_server(("127.0.0.1", 0))

    child.send({"id": 1, "kind": "hello", "protocol": 1})
    child.line()
    child.send(
        {
            "id": 2,
            "kind": "call",
            "program": {
                "kind": "predict",
                "fields": [{"name": "q", "role": "input"}, {"name": "a", "role": "output"}],
            },
            "lm": {
                "model": "openai/gpt-4.1-mini",
                "options": {
                    "api_base": f"http://127.0.0.1:{silent.getsockname()[1]}/v1",
                    "model_type": "chat",
                    "num_retries": 0,
                    "cache": False,
                },
            },
            "inputs": {"q": "Is anyone there?"},
        },
    )
    silent.settimeout(30)
    connection, _ = silent.accept()

    started = time.monotonic()

    child.requests.close()
    child.process.wait(5)

    assert child.process.returncode == 0
    assert time.monotonic() - started < 1
    connection.close()
    silent.close()


def test_spawned_python_exits_at_once_with_one_line_when_a_call_raises_a_base_exception(escaping_child: Child) -> None:
    started = time.monotonic()

    escaping_child.send(
        {
            "id": 1,
            "kind": "call",
            "program": {
                "kind": "predict",
                "fields": [{"name": "q", "role": "input"}, {"name": "a", "role": "output"}],
            },
            "lm": {"model": "openai/gpt-4.1-mini", "options": {}},
            "inputs": {"q": "?"},
        },
    )
    escaping_child.process.wait(10)

    assert escaping_child.process.stderr is not None
    assert escaping_child.process.returncode == 1
    assert escaping_child.process.stderr.read().decode().splitlines() == ["ruby-on-dspy: Escape: escaped"]
    assert time.monotonic() - started < AT_ONCE


def test_spawned_python_that_drew_a_progress_bar_exits_at_once_leaving_nothing_to_report(drawing_child: Child) -> None:
    drawing_child.send({"id": 1, "kind": "describe", "predictor": PREDICTOR})

    assert isinstance(lines.read(drawing_child.line(), "from_python"), Described)

    drawing_child.requests.close()
    _, stderr = drawing_child.process.communicate(timeout=AT_ONCE)

    assert (drawing_child.process.returncode, stderr.decode()) == (0, "")
