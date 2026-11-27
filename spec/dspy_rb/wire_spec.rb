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
  it "reads each reply as its struct" do
    reply = described_class.read('{"id":2,"kind":"described","instruction":"Answer.\n"}')

    expect(reply).to eq(DSPyRb::Wire::Described.new(id: 2, instruction: "Answer.\n"))
  end

  it "keeps an output's nested keys as Strings" do
    reply = described_class.read('{"id":3,"kind":"completed","outputs":{"scores":{"Paris":0.9}},"calls":[]}')

    expect(reply.outputs).to eq(scores: { "Paris" => 0.9 })
  end

  {
    "a repeated key" => '{"id":1,"id":1,"kind":"refused","reason":"r"}',
    "an unknown kind" => '{"id":1,"kind":"wave"}',
    "a missing key" => '{"id":1,"kind":"described"}',
    "an unknown key" => '{"id":1,"kind":"refused","reason":"r","note":"n"}',
    "a null where a key is omittable" => '{"id":null,"kind":"refused","reason":"r"}',
    "a line that is not JSON" => "{"
  }.each do |what, line|
    it "refuses #{what}" do
      expect { described_class.read(line) }.to raise_error(DSPyRb::Wire::Invalid)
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
  def call(**changes) = Support.model_call({}).merge(changes)

  def completed(**changes)
    JSON.generate({ id: 7, kind: "completed", outputs: { a: "a secret" }, calls: [] }.merge(changes))
  end

  {
    "an empty response model" => [{ calls: [{ response_model: "" }] }, "calls[0].response_model"],
    "a negative duration" => [{ calls: [{ duration_ms: -5 }] }, "calls[0].duration_ms"],
    "outputs that are not a Hash" => [{ outputs: [1] }, "outputs"],
    "a key it does not have" => [{ note: "a secret" }, "note"]
  }.each do |what, (changes, path)|
    it "names where #{what} departs, never a value, and keeps the request's id" do
      line = completed(**changes, calls: (changes[:calls] || []).map { call(**_1) })

      expect { described_class.read(line) }.to raise_error(DSPyRb::Wire::Invalid) do |error|
        expect([error.message, error.request]).to eq(["the reply to request 7 breaks the wire at #{path}", 7])
      end
    end
  end
end

RSpec.describe DSPyRb::Wire, "unrecorded calls" do
  it "carries a count beside the calls of every reply that has calls, none when left out" do
    with = described_class.read('{"id":3,"kind":"completed","outputs":{},"calls":[],"unrecorded":2}')
    failure = '{"ancestry":["E"],"message":"m","retryable":false}'
    without = described_class.read(%({"id":3,"kind":"failed","error":#{failure},"calls":[]}))

    expect([with.unrecorded, without.unrecorded]).to eq([2, 0])
    expect(DSPyRb::Wire::REPLIES.select { _1.schema.key?(:calls) }.map { _1.schema.key?(:unrecorded) }).to all(be(true))
  end
end

RSpec.describe DSPyRb::Wire, ".read of a line Ruby cannot place" do
  def named(line)
    described_class.read(line)
  rescue DSPyRb::Wire::Invalid => e
    e.request
  end

  it "takes a reply's id as its Ruby request, and from any other line only the request it names" do
    expect(named('{"id":7,"kind":"described"}')).to eq(7)
    expect(named('{"id":7,"kind":"wave"}')).to be_nil
    expect(named('{"id":99,"kind":"wave","request":7}')).to eq(7)
  end
end
