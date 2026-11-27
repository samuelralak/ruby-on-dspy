# frozen_string_literal: true

RSpec.describe DSPyRb::Wire do
  let(:predictor) do
    {
      kind: "predict",
      fields: [
        { name: "question", role: "input" },
        { name: "answer", role: "output" }
      ]
    }
  end

  describe ".write" do
    it "writes a request as one JSON line, leaving out the keys it does not have" do
      request = DSPyRb::Wire::CallRequest.new(
        id: 1,
        predictor:,
        lm: DSPyRb::LM.host(:task),
        inputs: { question: "q" }
      )

      expect(JSON.parse(described_class.write(request))).to eq(
        "id" => 1,
        "kind" => "call",
        "predictor" => {
          "kind" => "predict",
          "fields" => [
            { "name" => "question", "role" => "input" },
            { "name" => "answer", "role" => "output" }
          ]
        },
        "lm" => { "host" => "task" },
        "inputs" => { "question" => "q" }
      )
    end
  end

  describe ".read" do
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

  describe DSPyRb::Adapter do
    it "is DSPy's chat, JSON or XML adapter with its options" do
      expect(described_class.chat(use_json_adapter_fallback: false).to_h).to eq(
        kind: "chat",
        options: { use_json_adapter_fallback: false }
      )
      expect(described_class.json.kind).to eq("json")
      expect(described_class.xml.kind).to eq("xml")
    end
  end
end
