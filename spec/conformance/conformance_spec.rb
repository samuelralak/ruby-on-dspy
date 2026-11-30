# frozen_string_literal: true

require_relative "../support/comparison/golden"
require_relative "../support/conformance/conformance"
require_relative "../support/conformance/harness"

RSpec.describe "Conformance with DSPy's own docs examples" do
  include_context "with the harness running"

  Conformance::CASES.each do |kase|
    it "runs #{kase.example} as DSPy's docs code does, byte for byte, with its outcomes" do
      expect(Conformance::Fixtures.missing(kase)).to eq([]), "run `bundle exec rake conformance:fetch` first"

      python = Conformance::Harness.python(kase)
      ruby = Conformance::Harness.ruby(kase)

      expect(ruby[:requests]).to eq(python[:requests])
      expect(ruby[:outcomes]).to eq(python[:outcomes])

      # Every block's error is compared; those the case expects are the ones conformance:live passes.
      expect(ruby[:raised]).to eq(python[:raised])
      expect(ruby[:raised].to_h { [_1["block"], _1["class"]] }).to eq(kase.raises)

      # conformance:live runs each case that calls a model, and only those.
      expect(kase.live).to eq(ruby[:requests].any?)

      # No bodies to keep without a model call, and none kept from fetched data, which is never committed.
      if ruby[:requests].any? && kase.data.empty?
        golden = Comparison::Golden.for(kase, ruby[:requests], Conformance::Harness::GOLDEN)

        expect(Comparison::Golden.bodies(ruby[:requests])).to eq(golden)
      end
    end
  end
end
