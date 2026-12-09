# frozen_string_literal: true

agent = DSPyRb::ReAct["message -> reply", tools: [SaveContact.new], max_iters: 3]
result = agent.call(message: "Hi, Ana Lima here. Please use ana@example.com from now on.")

puts result.spend.calls.last.messages.find { |message| message.role == "tool" }.text
