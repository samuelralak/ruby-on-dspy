# frozen_string_literal: true

require_relative "../support/conformance/conformance"

RSpec.describe Conformance::Translation, "reading a case" do
  # A page whose first block raises, as a notebook cell may, and whose second runs on.
  let(:page) do
    Class.new do
      include Conformance::Translation

      def block1
        Float(Object.new)
      end

      def block2
        show "ran"
      end
    end
  end

  it "shows a block's error by its class and runs the next, giving back what each raised by the block" do
    kase = Conformance::Case.new(example: "a/page#2", translation: page, outcomes: ["shown"])

    allow(Conformance::Docs).to receive(:chain).with(kase).and_return(%w[a/page#1 a/page#2])

    translation, raised = described_class.run(kase)

    expect(described_class.outcomes(kase, translation, nil)).to eq("shown" => [{ "raised" => "TypeError" }, "ran"])
    expect(raised.map { described_class.raised(*_1) }).to eq([{ "block" => "a/page#1", "class" => "TypeError" }])
  end

  it "gives an error raised in Python by Python's class, with Python's message, as the reference gives DSPy's" do
    failure = DSPyRb::Wire::Failure.new(ancestry: %w[ValueError Exception], message: "no submit call", retryable: false)
    error = DSPyRb::DSPyError.new(failure, DSPyRb::Spend.new)

    expect(described_class.raised("a/page#1", error))
      .to eq("block" => "a/page#1", "class" => "ValueError", "message" => "no submit call")
  end
end
