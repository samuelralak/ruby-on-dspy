# frozen_string_literal: true

DSPyRb.configure do |config|
  config.before_call = ->(_pending) { raise "model calls run only inside a budget" }
end

summarize = DSPyRb::Predict["ticket -> summary"]

begin
  summarize.call(ticket: "Where is my order 3310?")
rescue RuntimeError => e
  puts e.message
end
