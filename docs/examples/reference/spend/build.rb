# frozen_string_literal: true

billed = {
  id: "call-1",
  model: "openai/gpt-4.1-mini",
  messages: [],
  settings: {},
  cache_hit: false,
  duration_ms: 900,
  outcome: "completed",
  cost: 0.0001012
}
cached = billed.merge(id: "call-2", cache_hit: true)

spend = DSPyRb::Spend.new(calls: [billed]) + DSPyRb::Spend.new(calls: [cached])

p spend.calls.map(&:cache_hit)
