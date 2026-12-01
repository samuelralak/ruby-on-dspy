# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Meter do
  def made(model)
    DSPyRb::Wire::Call.new(Support.model_call({}).merge(model:))
  end

  it "gives its own calls, then the nested requests', counting with Python's counts the calls it could not read" do
    meter = described_class.new

    meter.add(made("program"))
    meter.miss
    meter.nest(DSPyRb::Spend.new(calls: [made("judge")], unrecorded: 1, running: 1))

    spend = meter.spend(2, 1)

    expect([spend.calls.map(&:model), spend.unrecorded, spend.running]).to eq([%w[program judge], 4, 2])
  end

  it "holds still from its close: a call, one it could not read or a nested spend that comes later is not counted" do
    meter = described_class.new
    program = made("program")

    meter.add(program)
    meter.close
    meter.add(made("late"))
    meter.miss
    meter.nest(DSPyRb::Spend.new(calls: [made("judge")], unrecorded: 1))

    expect(meter.spend(0, 0)).to eq(DSPyRb::Spend.new(calls: [program]))
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Meter, "nesting a long compile's requests" do
  it "keeps each nested spend in place, making no Spend until its own is asked, so nesting takes linear time" do
    meter = described_class.new
    nested = DSPyRb::Spend.new(calls: [DSPyRb::Wire::Call.new(Support.model_call({}))])

    allow(DSPyRb::Spend).to receive(:new).and_call_original

    3.times { meter.nest(nested) }

    expect(DSPyRb::Spend).not_to have_received(:new)
    expect(meter.spend(0, 0).calls.size).to eq(3)
  end
end
