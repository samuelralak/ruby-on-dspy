# frozen_string_literal: true

RSpec.describe DSPyRb::Wire, ".write" do
  it "writes a request as one JSON line, leaving out the keys it does not have" do
    request = DSPyRb::Wire::CallRequest.new(
      id: 1,
      predictor: Support::ChannelPeer::PREDICTOR,
      lm: DSPyRb::LM.host(:task),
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

RSpec.describe DSPyRb::Wire, ".read" do
  it "reads each of Python's lines as its struct" do
    reply = described_class.read('{"id":2,"kind":"described","instruction":"Answer.\n"}')

    expect(reply).to eq(DSPyRb::Wire::Described.new(id: 2, instruction: "Answer.\n"))
  end

  it "keeps an output's nested keys as Strings" do
    reply = described_class.read('{"id":3,"kind":"completed","outputs":{"scores":{"Paris":0.9}}}')

    expect(reply.outputs).to eq(scores: { "Paris" => 0.9 })
  end

  it "reads a model call as progress, and a callback by Python's own id beside the request it serves" do
    progress = described_class.read(JSON.generate(id: 3, kind: "progress", call: Support.model_call({})))
    tool = described_class.read('{"id":9,"kind":"tool","request":3,"tool":"lookup","args":{"q":"x"}}')

    expect([progress.id, progress.call.model]).to eq([3, "task"])
    expect([tool.id, tool.request, tool.args]).to eq([9, 3, { q: "x" }])
  end
end

RSpec.describe DSPyRb::Wire, ".read of a line that is no message" do
  {
    "a repeated key" => '{"id":1,"id":1,"kind":"refused","reason":"r"}',
    "an unknown kind" => '{"id":1,"kind":"wave"}',
    "a missing key" => '{"id":1,"kind":"described"}',
    "an unknown key" => '{"id":1,"kind":"refused","reason":"r","note":"n"}',
    "a null where a key is omittable" => '{"id":null,"kind":"refused","reason":"r"}',
    "a line that is not JSON" => "{"
  }.each do |what, line|
    it "reads #{what} as a Fault, raising nothing" do
      expect(described_class.read(line)).to be_a(DSPyRb::Values::Fault)
    end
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

RSpec.describe DSPyRb::Wire, ".read of a reply that breaks the wire" do
  def completed(**changes)
    JSON.generate({ id: 7, kind: "completed", outputs: { a: "a secret" } }.merge(changes))
  end

  {
    "outputs that are not a Hash" => [{ outputs: [1] }, "outputs"],
    "a negative count" => [{ running: -1 }, "running"],
    "a key it does not have" => [{ note: "a secret" }, "note"]
  }.each do |what, (changes, path)|
    it "names where #{what} departs, never a value, and the request it belongs to" do
      fault = described_class.read(completed(**changes))

      expect([fault.reason, fault.request, fault.shape])
        .to eq(["the reply to request 7 breaks the wire at #{path}", 7, DSPyRb::Wire::Completed])
    end
  end
end

RSpec.describe DSPyRb::Wire, "unrecorded and running calls" do
  it "carries both counts on every reply that spends, none when left out" do
    with = described_class.read('{"id":3,"kind":"completed","outputs":{},"unrecorded":2,"running":1}')
    failure = '{"ancestry":["E"],"message":"m","retryable":false}'
    without = described_class.read(%({"id":3,"kind":"failed","error":#{failure}}))
    spending = [DSPyRb::Wire::Completed, DSPyRb::Wire::Failed, DSPyRb::Wire::Stopped, DSPyRb::Wire::Cancelled]

    expect([with.unrecorded, with.running, without.unrecorded, without.running]).to eq([2, 1, 0, 0])
    expect(spending.map { [_1.schema.key?(:unrecorded), _1.schema.key?(:running)] }).to all(eq([true, true]))
  end
end

RSpec.describe DSPyRb::Wire, ".read of a line Ruby cannot place" do
  def placed(line) = described_class.read(line).then { [_1.request, _1.callback] }

  it "takes a reply's or a model call's request from its id, and a callback's from its request beside its own id" do
    expect(placed('{"id":7,"kind":"described"}')).to eq([7, nil])
    expect(placed('{"id":7,"kind":"progress","call":{}}')).to eq([7, nil])
    expect(placed('{"id":99,"kind":"tool","request":7}')).to eq([7, 99])
    expect(placed('{"id":7,"kind":"wave"}')).to eq([nil, nil])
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
