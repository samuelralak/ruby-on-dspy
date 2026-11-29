# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Ending, "for a request's own end" do
  let(:spend) { DSPyRb::Spend.new(unrecorded: 1) }

  it "raises the error each end stands for, with the request's id and what it spent" do
    failure = { ancestry: %w[LMAuthError Exception], message: "no key", retryable: false }
    ends = [
      DSPyRb::Values::Loss.new(reason: "the Python process ended"),
      DSPyRb::Values::Fault.new(reason: "a line that is not JSON"),
      DSPyRb::Wire::Failed.new(id: 3, error: failure),
      DSPyRb::Wire::Stopped.new(id: 3, stop: { python_class: "BudgetExceeded", attributes: {} }),
      DSPyRb::Wire::Cancelled.new(id: 3),
      DSPyRb::Wire::Refused.new(id: 3, reason: "no such predictor"),
      DSPyRb::Wire::Described.new(id: 3, instruction: "d")
    ]
    errors = ends.map { described_class.error(nil, _1, spend, 3) }

    classes = [DSPyRb::Unavailable, DSPyRb::Malformed, DSPyRb::LMAuthError, DSPyRb::Stopped, DSPyRb::Cancelled]

    expect(errors.map(&:class)).to eq([*classes, DSPyRb::Refused, DSPyRb::Malformed])
    expect(errors.values_at(0, 2, 6).map(&:message))
      .to eq(["the Python process ended", "LMAuthError: no key", "an unexpected described reply"])
    expect(errors.map { [_1.request, _1.spend] }.uniq).to eq([[3, spend]])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Ending, "for an end a callback kept" do
  let(:spend) { DSPyRb::Spend.new(unrecorded: 1) }

  let(:reply) { DSPyRb::Wire::Completed.new(id: 3, outputs: {}) }

  def ended(kept)
    described_class.error(kept, reply, spend, 3)
  end

  it "raises it over the request's reply: a broken line as Malformed, a stop with the request's own spend" do
    broken = DSPyRb::Values::Fault.new(reason: "a callback for request 3 breaks the wire at args")
    stop = DSPyRb::Wire::Stop.new(python_class: "BudgetExceeded", attributes: { code: 75 })
    nested = DSPyRb::Stopped.new(stop, DSPyRb::Spend.new, 9)
    fatal = SignalException.new("INT")

    expect(ended(broken)).to be_a(DSPyRb::Malformed).and(have_attributes(message: broken.reason, spend:))
    expect(ended(nested)).to be_a(DSPyRb::Stopped).and(have_attributes(stop:, request: 3, spend:))
    expect(ended(fatal)).to equal(fatal)
  end
end
