# frozen_string_literal: true

require_relative "conformance"
require_relative "ledger"
require_relative "live"

RSpec.describe Conformance::Live, "without a provider's key" do
  it "refuses to start, naming each missing variable, before a Python or a request" do
    allow(DSPyRb::Runtime::Registry).to receive(:current).and_raise("a Python was started")

    env = { "OPENAI_API_KEY" => "spec-openai-key", "GEMINI_API_KEY" => "" }
    live = described_class.new(env:, out: StringIO.new)

    expect { live.run }
      .to raise_error(ArgumentError, "conformance:live needs ANTHROPIC_API_KEY, GEMINI_API_KEY in the environment")
  end
end

RSpec.describe Conformance::Live::Cut do
  it "cuts an evaluate's devset to five rows, as design 5.5 has the paid run" do
    evaluate = Class.new do
      def self.[](devset:, **)
        devset
      end
    end

    evaluate.singleton_class.prepend(described_class)

    expect(evaluate[devset: (1..9).to_a, metric: nil]).to eq([1, 2, 3, 4, 5])
  end
end
