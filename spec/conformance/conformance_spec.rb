# frozen_string_literal: true

require_relative "../parity/golden"
require_relative "conformance"
require_relative "harness"

RSpec.describe "Conformance with DSPy's own docs examples" do
  before(:all) { Conformance::Harness.start }

  after(:all) { Conformance::Harness.stop }

  Conformance::CASES.each do |kase|
    it "runs #{kase.example} as DSPy's docs code does, byte for byte, with its outcomes" do
      expect(Conformance::Fixtures.missing(kase)).to eq([]), "run `bundle exec rake conformance:fetch` first"

      python = Conformance::Harness.python(kase)
      ruby = Conformance::Harness.ruby(kase)

      expect(ruby[:requests]).to eq(python[:requests])
      expect(ruby[:outcomes]).to eq(python[:outcomes])

      # conformance:live runs each case that calls a model, and only those.
      expect(kase.live).to eq(ruby[:requests].any?)

      # A case that calls no model has no bodies to keep, and one that reads fetched data keeps none: its bodies hold
      # that data, which is never committed.
      if ruby[:requests].any? && kase.data.empty?
        golden = Parity::Golden.for(kase, ruby[:requests], Conformance::Harness::GOLDEN)

        expect(Parity::Golden.bodies(ruby[:requests])).to eq(golden)
      end
    end
  end
end
