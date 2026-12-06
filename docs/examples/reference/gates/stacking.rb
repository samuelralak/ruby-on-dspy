# frozen_string_literal: true

class OverBudget < StandardError; end

summarize = DSPyRb::Predict["ticket -> summary"]
outer = ->(_pending) { puts "outer asked" }
inner = ->(_pending) { puts "inner asked" }

middle = lambda do |_pending|
  puts "middle asked"
  raise OverBudget, "middle refused"
end

DSPyRb.context(before_call: outer) do
  DSPyRb.context(before_call: middle) do
    DSPyRb.context(before_call: inner) { summarize.call(ticket: "Where is my order 3310?") }
  end
rescue OverBudget => e
  puts e.message
end
