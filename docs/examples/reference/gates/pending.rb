# frozen_string_literal: true

summarize = DSPyRb::Predict["ticket -> summary"]

show = lambda do |pending|
  p pending.model
  p pending.messages.map(&:role)
  p pending.n
end

DSPyRb.context(before_call: show) do
  summarize.call(ticket: "Where is my order 3310?")
end
