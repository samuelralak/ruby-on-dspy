# frozen_string_literal: true

# part: listener

require "logger"

# Logs each model call, and never stops the work it belongs to.
class LoggedCalls
  def initialize(logger)
    @logger = logger
  end

  def call(model_call)
    return if model_call.outcome == "unsent"

    @logger.info("#{model_call.model} #{model_call.outcome}, cost #{model_call.cost || "unknown"}")
  rescue StandardError => e
    warn "A model call's log line failed: #{e.message}"
  end
end

# part: use

logger = Logger.new($stdout, formatter: ->(severity, _time, _program, message) { "#{severity} #{message}\n" })
summarize = DSPyRb::Predict["ticket -> summary"]

DSPyRb.context(on_call: LoggedCalls.new(logger)) do
  summarize.call(ticket: "Hi, I was charged twice for order 4521. Please refund one of the charges.")
end
