"""dspy-rb's Python side: a host serves a Ruby process with Channel, Hosting and serve."""

from dspy_rb.server.callbacks import RubyError
from dspy_rb.server.serve import current_component, serve
from dspy_rb.values import Hosting
from dspy_rb.wire.channel import Channel

__all__ = [
    "Channel",
    "Hosting",
    "RubyError",
    "current_component",
    "serve",
]
