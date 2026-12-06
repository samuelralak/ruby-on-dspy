# frozen_string_literal: true

agent = DSPyRb::ReAct["question -> answer", tools: [OrderStatus.new], max_iters: 1]
result = agent.call(question: "Where is order 4417?")

puts result.termination_reason
puts result.history.messages.last["turn_budget"]
