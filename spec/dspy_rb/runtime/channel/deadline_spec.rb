# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Deadline do
  let(:defaults) { { num_retries: 3, lm15_timeout: 600, litellm_timeout: 6000 } }

  let(:deadline) { described_class.new(DSPyRb::Wire::Welcome.new(Support.welcome(1, defaults:).except(:host))) }

  def call(lm, adapter = nil) = deadline.for(DSPyRb::Wire::CallRequest, { lm:, adapter: }.compact)

  it "allows every attempt DSPy may make, each its LM's timeout and a minute more" do
    lm = DSPyRb::LM["openai/m", timeout: 300, num_retries: 5]

    expect(call(lm, DSPyRb::Adapter.chat)).to eq(6 * 2 * 360)
    expect(call(lm, DSPyRb::Adapter.json)).to eq(6 * 360)
    expect(call(lm, DSPyRb::Adapter.chat(use_json_adapter_fallback: false))).to eq(6 * 360)
  end

  it "gives an evaluate the window of the calls it makes, since each one's line starts it again" do
    expect(deadline.for(DSPyRb::Wire::Evaluate, { lm: DSPyRb::LM["openai/m", timeout: 300] })).to eq(4 * 2 * 360)
  end

  it "takes DSPy's retries and each engine's own timeout when the LM sets none" do
    expect(call(DSPyRb::LM["openai/m", engine: "lm15"], DSPyRb::Adapter.json)).to eq(4 * 660)
    expect(call(DSPyRb::LM["openai/m", engine: "litellm"], DSPyRb::Adapter.json)).to eq(4 * 6060)
    expect(call(DSPyRb::LM["openai/m"])).to eq(4 * 2 * 6060)
  end

  it "gives hello its own window before any welcome" do
    expect(described_class.new.for(DSPyRb::Wire::Hello, {})).to eq(described_class::HELLO)
  end

  it "gives a describe its own short wait, and an attached call the host's deadline" do
    attached = described_class.new(DSPyRb::Wire::Welcome.new(Support.welcome(1)))

    expect(deadline.for(DSPyRb::Wire::Describe, {})).to eq(described_class::DESCRIBE)
    expect(attached.for(DSPyRb::Wire::CallRequest, { lm: DSPyRb::LM.host(:task) })).to eq(0.5)
  end
end
