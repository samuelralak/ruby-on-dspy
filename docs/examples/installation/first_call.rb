# frozen_string_literal: true

# part: configure

require "ruby-on-dspy"

DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-4.1-mini"]
end

# part: call

predict = DSPyRb::Predict["question -> answer"]

puts predict.call(question: "What is the capital of France?").answer
