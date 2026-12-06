# frozen_string_literal: true

# part: configure

require "ruby-on-dspy"

DSPyRb.configure do |config|
  config.lm = DSPyRb::LM["openai/gpt-6-luna", reasoning_effort: "none"]
end

# part: call

predict = DSPyRb::Predict["question -> answer"]

puts predict.call(question: "What is the capital of France?").answer
