"""DSPy's own streamify over one call: each StreamResponse and StatusMessage written to Ruby as DSPy yields it."""

import functools
from typing import cast

import dspy
from dspy.streaming import StatusMessage, StreamListener, StreamResponse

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
    fresh = [_listener(module, each) for each in listeners]
    prediction = None

    # Drained to its end on this pool thread, so the call has ended, and every line is written, before the reply.
    for value in dspy.streamify(module, stream_listeners=fresh, async_streaming=False)(**exchange.inputs):
        if isinstance(value, dspy.Prediction):
            prediction = value
        elif not exchange.stopped():
            channel.write(lines.line_or_raise(shapes.Streamed(id=exchange.request, value=_value(value))))

    return cast("dspy.Prediction", prediction)


# DSPy's own, its predict the predictor at the path Ruby gives, in the module or the program stand-in holding it.
def _listener(module: dspy.Module, each: shapes.StreamListener) -> StreamListener:
    predict = None if each.predict_path is None else functools.reduce(getattr, each.predict_path.split("."), module)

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
