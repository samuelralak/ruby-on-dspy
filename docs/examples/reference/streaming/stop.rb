# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
stream = DSPyRb.streamify(summarize, stream_listeners: [DSPyRb::StreamListener["summary"]])

stopped = stream.call(ticket: "Where is my refund for order 4521?") { break :stopped }

p stopped
