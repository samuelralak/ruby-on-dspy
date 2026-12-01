# frozen_string_literal: true

require "logger"

logger = Logger.new($stdout, formatter: ->(severity, _time, _program, message) { "#{severity} #{message}\n" })
summarize = DSPyRb::Predict["ticket -> summary"]

log_call = lambda do |call|
  logger.info("#{call.model} #{call.outcome}, cost #{call.cost || "unknown"}") unless call.outcome == "unsent"
end

DSPyRb.context(on_call: log_call) do
  summarize.call(ticket: "Hi, I was charged twice for order 4521. Please refund one of the charges.")
end
