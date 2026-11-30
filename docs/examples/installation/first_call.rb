# frozen_string_literal: true

# part: configure

require "dspy_rb"

DSPyRb.configure do |c|
  c.lm = DSPyRb::LM["openai/gpt-4.1-mini", temperature: 1.0]
  c.env = { "OPENAI_API_KEY" => ENV.fetch("OPENAI_API_KEY") }
end

# part: call

answer = DSPyRb::Predict["question -> answer"]

puts answer.call(question: "What is the capital of France?").answer
