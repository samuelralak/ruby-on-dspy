# frozen_string_literal: true

RSpec.describe DSPyRb::Wire, ".write" do
  it "writes a request as one JSON line, leaving out the keys it does not have" do
    request = DSPyRb::Wire::CallRequest.new(
      id: 1,
      predictor: Support::ChannelPeer::PREDICTOR,
      lm: DSPyRb::Wire::LM.new(model: "openai/task", options: {}),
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
      "lm" => { "model" => "openai/task", "options" => {} },
      "inputs" => { "q" => "?" }
    )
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
