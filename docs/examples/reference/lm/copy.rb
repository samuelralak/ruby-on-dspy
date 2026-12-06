# frozen_string_literal: true

lm = DSPyRb::LM["openai/gpt-6-luna", reasoning_effort: "none", temperature: 0.0]
varied = lm.copy(temperature: 1.0, rollout_id: 1)

p lm.kwargs[:temperature]
p varied.kwargs[:temperature]
p varied.kwargs[:rollout_id]

begin
  lm.copy(model: "openai/gpt-6-sol")
rescue DSPyRb::Error => e
  puts e.message
end
