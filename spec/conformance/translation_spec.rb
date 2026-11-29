# frozen_string_literal: true

require_relative "conformance"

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

  it "shows a block's error by its class and runs the next, giving back what each raised" do
    kase = Conformance::Case.new(example: "a/page#2", translation: page, outcomes: ["shown"])

    allow(Conformance::Docs).to receive(:chain).with(kase).and_return(%w[a/page#1 a/page#2])

    outcomes, errors = described_class.read(kase)

    expect(outcomes).to eq("shown" => [{ "raised" => "TypeError" }, "ran"])
    expect(errors.map(&:class)).to eq([TypeError])
  end
end

RSpec.describe Conformance::Docs, "chaining a case's blocks" do
  it "runs each block its example continues, and each a swap stands in for, in page order" do
    swap = Conformance::Swap.new(block: "tutorials/rag#8", python: "", because: "")
    kase = Conformance::Case.new(example: "tutorials/rag#14", translation: Class, outcomes: [], swaps: [swap])

    expect(described_class.chain(kase).map { _1.split("#").last })
      .to eq(%w[7 8 10 11 12 14])
    expect(%w[cheatsheet#4 api/primitives/Example#doc3].map { described_class.method_for(_1) }).to eq(%i[block4 doc3])
  end
end
