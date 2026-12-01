# frozen_string_literal: true

unpriced = DSPyRb::DummyLM[[{ summary: "Customer asks where order 3310 is." }]]
budget = JobBudget.new(limit: BigDecimal("0.05"))
summarize = DSPyRb::Predict["ticket -> summary"]

DSPyRb.context(lm: unpriced, before_call: budget.method(:reserve), on_call: budget.method(:settle)) do
  summarize.call(ticket: "Where is my order 3310?")
end

puts format("$%.6f left", budget.left)
