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

RSpec.describe DSPyRb::PendingCall do
  it "makes the call it would have been once it is never sent: unsent, free, with no usage, the rest its own" do
    messages = [{ role: "user", text: "Capital of France?" }]
    settings = { max_tokens: 9 }
    pending = described_class.new(id: "c1", component: "answer", model: "m", messages:, settings:, n: 2)

    expect(pending.unsent.to_h).to eq(
      id: "c1",
      component: "answer",
      model: "m",
      messages:,
      settings:,
      cache_hit: false,
      duration_ms: 0,
      outcome: "unsent",
      cost: 0.0
    )
  end
end
