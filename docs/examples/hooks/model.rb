# frozen_string_literal: true

require "dspy-rb"

DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-4.1-mini", timeout: 60, num_retries: 2]
end
