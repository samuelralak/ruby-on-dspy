# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]
stream = DSPyRb.streamify(summarize, stream_listeners: [DSPyRb::StreamListener["summary"]])

result = stream.call(ticket: "Hi, I was charged twice for order 4521. Please refund one of the charges.") do |value|
  print value.chunk
end

puts
p result.to_h
