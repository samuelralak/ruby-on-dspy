# frozen_string_literal: true

DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-4.1-mini", timeout: 60, num_retries: 2]
  config.before_call = ->(_pending) { raise "model calls run only inside a job" }
end
