# frozen_string_literal: true

require "logger"

logger = Logger.new($stdout)
summarize = DSPyRb::Predict["ticket -> summary"]
ticket = "Hi, I was charged twice for order 4521. Please refund one of the charges."
log_call = ->(call) { logger.info("#{call.model} #{call.outcome}, cost #{call.cost}") }

DSPyRb.context(on_call: log_call) do
  summarize.call(ticket:)
end
