# frozen_string_literal: true

require_relative "../support/comparison/golden"
require_relative "../support/parity/parity"

RSpec.describe "Parity with DSPy written by hand" do
  before(:all) { Parity::Harness.start }

  after(:all) { Parity::Harness.stop }

  Parity::CASES.each do |kase|
    describe kase.name do
      let(:ruby) { Parity::Harness.ruby(kase) }

      it "sends DSPy's own requests byte for byte, with its outputs and raw instructions" do
        python = Parity::Harness.python(kase)

        expect(python[:warnings]).to match(kase.warns.map { start_with(_1) })
        expect(ruby[:requests]).to eq(python[:requests])
        expect(ruby[:outcomes]).to eq(python[:outcomes])
        expect(Parity::Verdict.misreported(kase, ruby)).to eq([])
        expect(ruby[:gated]).to match_array(kase.gated ? ruby[:calls].flatten.map(&:id) : [])

        golden = Comparison::Golden.for(kase, ruby[:requests], Parity::Harness::GOLDEN)

        expect(Comparison::Golden.bodies(ruby[:requests])).to eq(golden)
      end

      kase.controls.each do |control|
        it "catches #{control.name}" do
          python = Parity::Harness.python(kase, control)

          expect(Parity::Verdict.difference(ruby, python)).to eq(control.differs)
          expect(python[:warnings]).to match(control.warns ? [start_with(control.warns)] : [])
        end
      end
    end
  end
end
