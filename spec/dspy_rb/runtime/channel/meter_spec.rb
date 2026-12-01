# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Meter do
  def made(model)
    DSPyRb::Wire::Call.new(Support.model_call({}).merge(model:))
  end

  it "gives its own calls, then the nested requests' kept in place, counting with Python's those it couldn't read" do
    meter = described_class.new
    nested = DSPyRb::Spend.new(calls: [made("judge")], unrecorded: 1, running: 1)

    allow(DSPyRb::Spend).to receive(:new).and_call_original
    meter.add(made("program"))
    meter.miss
    meter.nest(nested)

    expect(DSPyRb::Spend).not_to have_received(:new)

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
