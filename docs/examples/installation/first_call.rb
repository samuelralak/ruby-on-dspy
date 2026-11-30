# frozen_string_literal: true

# part: configure

require "dspy-rb"

DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-4.1-mini", temperature: 1.0]
end

# part: call

predict = DSPyRb::Predict["question -> answer"]

puts predict.call(question: "What is the capital of France?").answer
