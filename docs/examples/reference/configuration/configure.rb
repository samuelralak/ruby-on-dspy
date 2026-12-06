# frozen_string_literal: true

require "ruby-on-dspy"

DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-6-luna", reasoning_effort: "none"]
end
