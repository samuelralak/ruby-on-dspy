# frozen_string_literal: true

lm = DSPyRb::LM["openai/gpt-4.1-mini", temperature: 1.0]

lm.call("Say hello in French.")
