# frozen_string_literal: true

RSpec.describe DSPyRb::Adapter do
  it "is DSPy's chat, JSON or XML adapter with its options" do
    expect(described_class.chat(use_json_adapter_fallback: false).to_h).to eq(
      kind: "chat",
      options: { use_json_adapter_fallback: false }
    )
    expect([described_class.json.kind, described_class.xml.kind]).to eq(%w[json xml])
  end
end
