"""The stand-in provider as a test drives it: its rules set, and the requests it recorded read back."""

import json
import urllib.request
from collections.abc import Mapping
from typing import cast

from tests.support.bounds import WAIT


def script(url: str, *rules: Mapping[str, object]) -> None:
    """Have the provider at `url` answer by `rules`, the requests it recorded cleared, as the specs' Support.script."""
    for path, body in (("/__reset", {}), ("/__script", {"rules": [dict(rule) for rule in rules]})):
        headers = {"Content-Type": "application/json"}
        request = urllib.request.Request(url + path, json.dumps(body).encode(), headers)  # noqa: S310 - the provider's URL.

        with urllib.request.urlopen(request, timeout=WAIT):  # noqa: S310 - the provider's URL, on 127.0.0.1.
            pass


def recorded(url: str) -> list[dict[str, str]]:
    """Give each request the provider at `url` recorded since its rules were set: its path and body."""
    with urllib.request.urlopen(f"{url}/__recorded", timeout=WAIT) as answer:  # noqa: S310 - as above.
        return cast("dict[str, list[dict[str, str]]]", json.load(answer))["requests"]
