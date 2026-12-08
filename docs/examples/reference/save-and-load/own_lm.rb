# frozen_string_literal: true

sol = DSPyRb::LM["openai/gpt-6-sol", reasoning_effort: "none"]
reply = DSPyRb::Predict["ticket -> reply", lm: sol]
saved = reply.dump_state["lm"]

p saved["model"]
p saved["reasoning_effort"]
p saved.key?("api_key")
