"""dspy-rb's Python side: a host serves a Ruby process with Channel and serve."""

from dspy_rb.server.serve import current_component, serve
from dspy_rb.wire.channel import Channel

__all__ = [
    "Channel",
    "current_component",
    "serve",
]
