# frozen_string_literal: true

class Unbudgeted < StandardError; end

DSPyRb.configure do |config|
  config.before_call = ->(_pending) { raise Unbudgeted, "no budget for a call made outside a job" }
end

begin
  DSPyRb::Predict["ticket -> summary"].call(ticket: "Where is my order 3310?")
rescue Unbudgeted => e
  puts e.message
end
