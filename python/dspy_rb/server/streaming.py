"""DSPy's own streamify over one call: each StreamResponse and StatusMessage written to Ruby as DSPy yields it."""

from typing import cast

import dspy
from dspy.streaming import StatusMessage, StreamListener, StreamResponse

from dspy_rb.server import standins
from dspy_rb.server.traffic import Exchange
from dspy_rb.wire import lines, shapes
from dspy_rb.wire.channel import Channel


def streamed(
    module: dspy.Module,
    listeners: list[shapes.StreamListener],
    exchange: Exchange,
    channel: Channel,
) -> dspy.Prediction:
    """Run `module` under DSPy's sync streaming, as Ruby's block is sync, and give its Prediction.

    A cancel stops what starts next, never the model call running, which ends and is recorded as any call's does.
    """
    # Built for each call: one of DSPy's that has ended streams nothing more (streaming/streaming_listener.py:157-166).
    fresh = [listener(module, each) for each in listeners]
    prediction = None

    # Drained to its end on this pool thread, so the call has ended, and every line is written, before the reply.
    for value in dspy.streamify(module, stream_listeners=fresh, async_streaming=False)(**exchange.inputs):
        if isinstance(value, dspy.Prediction):
            prediction = value
        elif not exchange.stopped():
            channel.write(lines.line_or_raise(shapes.Streamed(id=exchange.request, value=_value(value))))

    return cast("dspy.Prediction", prediction)


def listener(module: dspy.Module, each: shapes.StreamListener) -> StreamListener:
    """Make DSPy's own listener, its predict the leaf of the part Ruby names, found among the parts as a call's is."""
    part = None if each.predict_path is None else standins.part(module, each.predict_path)

    if each.predict_path is not None and part is None:
        reason = f"a stream listener's predict_path {each.predict_path} names no part of the program"

        raise lines.RefusedError(reason)

    # The leaf its calls go through, first in DSPy's names, as Ruby's component_name names it.
    predict = None if part is None else part.named_predictors()[0][1]

    return StreamListener(each.signature_field_name, predict, each.predict_name, bool(each.allow_reuse))


def _value(value: object) -> shapes.StreamResponse | shapes.StatusMessage:
    if isinstance(value, StatusMessage):
        return shapes.StatusMessage(message=value.message)

    response = cast("StreamResponse", value)

    return shapes.StreamResponse(
        predict_name=response.predict_name,
        signature_field_name=response.signature_field_name,
        chunk=response.chunk,
        is_last_chunk=response.is_last_chunk,
    )
