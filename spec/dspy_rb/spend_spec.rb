# frozen_string_literal: true

RSpec.describe DSPyRb::Spend do
  def call(model) = DSPyRb::Call.new(Support.model_call({}).merge(model:))

  it "spends nothing until told, and sums two spends as one, a program's from its predictors'" do
    first = described_class.new(calls: [call("a")], unrecorded: 1, request: 3)
    second = described_class.new(calls: [call("b")], running: 2, request: 4)
    sum = described_class.new + first + second

    expect([sum.calls.map(&:model), sum.unrecorded, sum.running, sum.request]).to eq([%w[a b], 1, 2, nil])
  end

  it "refuses a count below zero" do
    expect { described_class.new(unrecorded: -1) }.to raise_error(Dry::Struct::Error, /unrecorded/)
  end
end
