# frozen_string_literal: true

lm = DSPyRb::LM["openai/gpt-6-luna", reasoning_effort: "none", temperature: 1.0]

lm.call("Say hello in French.")
