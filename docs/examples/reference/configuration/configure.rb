# frozen_string_literal: true

require "ruby-on-dspy"

DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-4.1-mini"]
end
