# frozen_string_literal: true

require_relative "../support/conformance/conformance"
require_relative "../support/conformance/ledger"
require_relative "../support/conformance/compiles"

RSpec.describe Conformance::Compiles do
  it "raises the ledger's Over, which ends the run, where any other error is the case's failure" do
    kase = instance_double(Parity::Case, runs: [Parity::Run.new(inputs: {})])

    allow(kase).to receive(:program).and_return(-> { raise Conformance::Ledger::Over, "stopped" })

    expect { described_class.failure(kase) }.to raise_error(Conformance::Ledger::Over, "stopped")
  end
end
