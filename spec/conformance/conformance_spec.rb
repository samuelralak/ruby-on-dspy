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

      # Each block's error, whatever the case shows, is compared; those the case expects are what conformance:live
      # passes.
      expect(ruby[:raised]).to eq(python[:raised])
      expect(ruby[:raised].to_h { [_1["block"], _1["class"]] }).to eq(kase.raises)

      # conformance:live runs each case that calls a model, and only those.
      expect(kase.live).to eq(ruby[:requests].any?)

      # A case that calls no model has no bodies to keep, and one that reads fetched data keeps none: its bodies hold
      # that data, which is never committed.
      if ruby[:requests].any? && kase.data.empty?
        golden = Comparison::Golden.for(kase, ruby[:requests], Conformance::Harness::GOLDEN)

        expect(Comparison::Golden.bodies(ruby[:requests])).to eq(golden)
      end
    end
  end
end
