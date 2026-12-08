# frozen_string_literal: true

RSpec.describe DSPyRb::Spend do
  def call(model)
    DSPyRb::Call.new(Support.model_call({}).merge(model:))
  end

  it "spends nothing until told, and sums two spends as one, a program's from its predictors'" do
    first = described_class.new(calls: [call("a")], unrecorded: 1)
    second = described_class.new(calls: [call("b")], running: 2)
    sum = described_class.new + first + second

    expect([sum.calls.map(&:model), sum.unrecorded, sum.running]).to eq([%w[a b], 1, 2])
  end

  it "goes through Marshal whole, its calls too" do
    spend = described_class.new(calls: [call("a")]).freeze
    loaded = Marshal.load(Marshal.dump(spend))

    expect(loaded).to eq(spend)
  end

  it "refuses a count below zero, and a request, which its error carries instead" do
    expect([described_class.valid?(unrecorded: -1), described_class.valid?(request: 3)]).to eq([false, false])
  end
end
