# frozen_string_literal: true

RSpec.describe DSPyRb::Wire, "unrecorded and running calls" do
  it "carries both counts on every reply that spends, none when left out" do
    with = DSPyRb::Wire::Completed.new(id: 3, outputs: {}, unrecorded: 2, running: 1)
    failure = { ancestry: ["E"], message: "m", retryable: false }
    without = DSPyRb::Wire::Failed.new(id: 3, error: failure)
    spending = [
      DSPyRb::Wire::Completed,
      DSPyRb::Wire::Generated,
      DSPyRb::Wire::Failed,
      DSPyRb::Wire::Stopped,
      DSPyRb::Wire::Cancelled
    ]

    expect([with.unrecorded, with.running, without.unrecorded, without.running]).to eq([2, 1, 0, 0])
    expect(spending.map { [_1.schema.key?(:unrecorded), _1.schema.key?(:running)] }).to all(eq([true, true]))
  end
end
