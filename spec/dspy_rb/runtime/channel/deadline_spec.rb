# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Deadline, "for a request that makes model calls" do
  let(:defaults) { { num_retries: 3, lm15_timeout: 600, litellm_timeout: 6000 } }

  let(:deadline) { described_class.new(DSPyRb::Wire::Welcome.new(Support.welcome(1, defaults:).except(:host))) }

  def call(lm, adapter = nil)
    deadline.for(DSPyRb::Wire::CallRequest, { lm:, adapter: }.compact)
  end

  it "allows every attempt DSPy may make, each its LM's timeout and a minute more" do
    lm = DSPyRb::LM["openai/m", timeout: 300, num_retries: 5].description

    expect(call(lm, DSPyRb::Adapter.chat)).to eq(6 * 2 * 360)
    expect(call(lm, DSPyRb::Adapter.json)).to eq(6 * 360)
    expect(call(lm, DSPyRb::Adapter.chat(use_json_adapter_fallback: false))).to eq(6 * 360)
  end

  it "gives an evaluate the window of the calls it makes, since each one's line starts it again" do
    lm = DSPyRb::LM["openai/m", timeout: 300].description

    expect(deadline.for(DSPyRb::Wire::Evaluate, { lm: })).to eq(4 * 2 * 360)
  end

  it "takes DSPy's retries and each engine's own timeout when the LM sets none" do
    expect(call(DSPyRb::LM["openai/m", engine: "lm15"].description, DSPyRb::Adapter.json)).to eq(4 * 660)
    expect(call(DSPyRb::LM["openai/m", engine: "litellm"].description, DSPyRb::Adapter.json)).to eq(4 * 6060)
    expect(call(DSPyRb::LM["openai/m"].description)).to eq(4 * 2 * 6060)
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Deadline, "for a direct call" do
  let(:defaults) { { num_retries: 3, lm15_timeout: 600, litellm_timeout: 6000 } }

  let(:deadline) { described_class.new(DSPyRb::Wire::Welcome.new(Support.welcome(1, defaults:).except(:host))) }

  def generated(options = {}, **lm_options)
    lm = DSPyRb::LM["openai/m", **lm_options].description

    deadline.for(DSPyRb::Wire::Generate, { lm:, prompt: "Hi", options: })
  end

  it "allows every attempt its LM may make, with no adapter's fallback, the call's own timeout first" do
    expect(generated).to eq(4 * 6060)
    expect(generated(timeout: 300, num_retries: 0)).to eq(360)
    expect(generated({ timeout: 120 }, timeout: 300, num_retries: 1)).to eq(2 * 180)
  end

  it "allows each of its candidates in turn, as many as the call asks for, else its LM" do
    expect(generated({ n: 3 }, timeout: 300)).to eq(3 * 4 * 360)
    expect(generated({ num_generations: 2 }, timeout: 300)).to eq(2 * 4 * 360)
    expect(generated({}, timeout: 300, n: 2)).to eq(2 * 4 * 360)
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Deadline, "for a request that makes no model call" do
  let(:deadline) { described_class.new(DSPyRb::Wire::Welcome.new(Support.welcome(1).except(:host))) }

  it "gives hello its own window before any welcome, and a load the long one a download needs" do
    expect(described_class.new.for(DSPyRb::Wire::Hello, {})).to eq(described_class::HELLO)
    expect(deadline.for(DSPyRb::Wire::Load, {})).to eq(described_class::LOAD)
  end

  it "gives a describe its own short wait, as it does an evaluate that names no LM, which makes no model call" do
    expect(deadline.for(DSPyRb::Wire::Describe, {})).to eq(described_class::DESCRIBE)
    expect(deadline.for(DSPyRb::Wire::Evaluate, {})).to eq(described_class::DESCRIBE)
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Deadline, "on a host" do
  let(:attached) { described_class.new(DSPyRb::Wire::Welcome.new(Support.welcome(1))) }

  # A whole wait for a permit and a whole call, each the host's deadline of 0.5 s, and a minute more.
  let(:hosted) { (2 * 0.5) + described_class::ATTEMPT_SLACK }

  it "gives a call two host deadlines and slack, a describe and a permute their own short wait, a load its long one" do
    expect(attached.for(DSPyRb::Wire::CallRequest, { lm: DSPyRb::LM.host(:task).description })).to eq(hosted)
    expect([DSPyRb::Wire::DescribeTool, DSPyRb::Wire::Permute].map { attached.for(_1, {}) }).to all(eq(60))
    expect(attached.for(DSPyRb::Wire::Load, {})).to eq(described_class::LOAD)
  end

  it "gives an evaluate or a metric naming no LM a call's window, since the host's own LM serves it" do
    expect([DSPyRb::Wire::Evaluate, DSPyRb::Wire::Measure].map { attached.for(_1, {}) }).to eq([hosted, hosted])
  end
end
