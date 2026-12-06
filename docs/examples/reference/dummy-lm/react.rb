# frozen_string_literal: true

look_up = {
  next_thought: "Look up the order.",
  tool_calls: { tool_calls: [{ name: "order_status", args: { order_number: "4417" } }] }
}
submit = {
  next_thought: "The order has shipped.",
  tool_calls: { tool_calls: [{ name: "submit", args: { answer: "Order 4417 has shipped." } }] }
}
agent = DSPyRb::ReAct["question -> answer", tools: [OrderStatus.new]]

result = DSPyRb.context(lm: DSPyRb::DummyLM[[look_up, submit]]) do
  agent.call(question: "Where is order 4417?")
end

puts result.answer
puts result.termination_reason
