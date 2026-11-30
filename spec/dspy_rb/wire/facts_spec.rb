# frozen_string_literal: true

RSpec.describe DSPyRb::Call do
  it "carries DSPy's own cost of the call and its details, each absent when DSPy gives none" do
    made = { id: "c1", model: "m", messages: [], settings: {}, cache_hit: false, duration_ms: 1, outcome: "completed" }
    unknown = { kind: "unknown", reason: "no matching pricing entry" }

    priced = described_class.new(**made, instruction: "i", cost: 1.08e-05, cost_details: { kind: "estimate" })
    unpriced = described_class.new(**made, instruction: "i", cost_details: unknown)
    bare = described_class.new(**made, instruction: "i")

    expect([priced.cost, priced.cost_details, unpriced.cost, unpriced.cost_details, bare.cost_details])
      .to eq([1.08e-05, { kind: "estimate" }, nil, unknown, nil])
  end
end
