# frozen_string_literal: true

agent = DSPyRb::ReAct["question -> answer", tools: [OrderStatus.new, OrderDetails.new, OrderPrediction.new]]
result = agent.call(question: "Where is order 4417?")

puts result.spend.calls.last.messages.find { |message| message.role == "tool" }.text
