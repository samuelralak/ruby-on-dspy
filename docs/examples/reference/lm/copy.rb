# frozen_string_literal: true

lm = DSPyRb::LM["openai/gpt-4.1-mini", temperature: 0.0, max_tokens: 1000]
varied = lm.copy(temperature: 1.0, rollout_id: 1)

p lm.kwargs
p varied.kwargs

begin
  lm.copy(model: "openai/gpt-4.1")
rescue DSPyRb::Error => e
  puts e.message
end
