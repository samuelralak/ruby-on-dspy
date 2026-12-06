# frozen_string_literal: true

DSPyRb.configure do |config|
  config.adapter = DSPyRb::Adapter.json
end

result = DSPyRb::Predict["question -> answer"].call(question: "What is the capital of France?")

puts result.spend.calls.first.messages[1].text
