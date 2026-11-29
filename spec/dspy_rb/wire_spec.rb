# frozen_string_literal: true

RSpec.describe DSPyRb::Wire, ".write" do
  it "writes a request as one JSON line, leaving out the keys it does not have" do
    request = DSPyRb::Wire::CallRequest.new(
      id: 1,
      predictor: Support::ChannelPeer::PREDICTOR,
      lm: DSPyRb::Wire::HostLM.new(host: "task"),
      inputs: { q: "?" }
    )

    expect(JSON.parse(described_class.write(request))).to eq(
      "id" => 1,
      "kind" => "call",
      "predictor" => {
        "kind" => "predict",
        "fields" => [
          { "name" => "q", "role" => "input" },
          { "name" => "a", "role" => "output" }
        ]
      },
      "lm" => { "host" => "task" },
      "inputs" => { "q" => "?" }
    )
  end
end

RSpec.describe DSPyRb::Adapter do
  it "is DSPy's chat, JSON or XML adapter with its options" do
    expect(described_class.chat(use_json_adapter_fallback: false).to_h).to eq(
      kind: "chat",
      options: { use_json_adapter_fallback: false }
    )
    expect([described_class.json.kind, described_class.xml.kind]).to eq(%w[json xml])
  end
end

RSpec.describe DSPyRb::Wire, "unrecorded and running calls" do
  it "carries both counts on every reply that spends, none when left out" do
    with = DSPyRb::Wire::Completed.new(id: 3, outputs: {}, unrecorded: 2, running: 1)
    failure = { ancestry: ["E"], message: "m", retryable: false }
    without = DSPyRb::Wire::Failed.new(id: 3, error: failure)
    spending = [
      DSPyRb::Wire::Completed,
      DSPyRb::Wire::Generated,
      DSPyRb::Wire::Failed,
      DSPyRb::Wire::Stopped,
      DSPyRb::Wire::Cancelled
    ]

    expect([with.unrecorded, with.running, without.unrecorded, without.running]).to eq([2, 1, 0, 0])
    expect(spending.map { [_1.schema.key?(:unrecorded), _1.schema.key?(:running)] }).to all(eq([true, true]))
  end
end

RSpec.describe DSPyRb::Wire, ".write of Ruby's own lines" do
  it "writes an answer, an exception naming the request it carries back, and a cancel with no id of its own" do
    failure = DSPyRb::Wire::RubyFailure.new(ruby_class: "ArgumentError", message: "m", fatal: false, of: 4)

    written = [
      DSPyRb::Wire::Returned.new(id: 1, value: [1, nil]),
      DSPyRb::Wire::Raised.new(id: 2, error: failure),
      DSPyRb::Wire::Cancel.new(of: 3)
    ].map { JSON.parse(described_class.write(_1)) }

    expect(written.first).to eq("id" => 1, "kind" => "returned", "value" => [1, nil])
    expect([written[1].dig("error", "of"), written.last]).to eq([4, { "kind" => "cancel", "of" => 3 }])
  end

  it "refuses a returned value JSON cannot carry, naming where" do
    expect { DSPyRb::Wire::Returned.new(id: 1, value: { at: Time.at(0) }) }
      .to raise_error(DSPyRb::Error, "value.at is a Time, which JSON cannot carry")
  end
end

RSpec.describe DSPyRb::Call do
  it "carries DSPy's own cost of the call and its details, each absent when DSPy gives none" do
    made = { model: "m", messages: [], settings: {}, cache_hit: false, duration_ms: 1, outcome: "completed" }
    unknown = { kind: "unknown", reason: "no matching pricing entry" }

    priced = described_class.new(**made, instruction: "i", cost: 1.08e-05, cost_details: { kind: "estimate" })
    unpriced = described_class.new(**made, instruction: "i", cost_details: unknown)
    bare = described_class.new(**made, instruction: "i")

    expect([priced.cost, priced.cost_details, unpriced.cost, unpriced.cost_details, bare.cost_details])
      .to eq([1.08e-05, { kind: "estimate" }, nil, unknown, nil])
  end
end
