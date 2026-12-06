# frozen_string_literal: true

agent = DSPyRb::ReAct["question -> answer", tools: [OrderStatus.new], max_iters: 4]
result = agent.call(question: "Where is order 4417?")

puts result.termination_reason
pp result.history.messages.first
