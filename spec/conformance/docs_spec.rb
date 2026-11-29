# frozen_string_literal: true

require_relative "../support/conformance/conformance"

RSpec.describe Conformance::Docs, "chaining a case's blocks" do
  it "runs each block its example continues, and each a swap stands in for, in page order" do
    swap = Conformance::Swap.new(block: "tutorials/rag#8", python: "", because: "")
    kase = Conformance::Case.new(example: "tutorials/rag#14", translation: Class, outcomes: [], swaps: [swap])

    expect(described_class.chain(kase).map { _1.split("#").last })
      .to eq(%w[7 8 10 11 12 14])
    expect(%w[cheatsheet#4 api/primitives/Example#doc3].map { described_class.method_for(_1) }).to eq(%i[block4 doc3])
  end
end
