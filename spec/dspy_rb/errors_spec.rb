# frozen_string_literal: true

require "open3"

RSpec.describe DSPyRb::Error do
  it "is the base of every error the gem raises, itself a StandardError" do
    errors = [
      DSPyRb::SetupError,
      DSPyRb::Refused,
      DSPyRb::Unavailable,
      DSPyRb::Malformed,
      DSPyRb::Stopped,
      DSPyRb::Cancelled,
      DSPyRb::DSPyError
    ]

    expect(errors).to all(be < described_class)
    expect(described_class).to be < StandardError
  end
end

RSpec.describe DSPyRb::Stopped do
  it "carries the host's class and attributes, and what was spent before it" do
    stop = DSPyRb::Wire::Stop.new(python_class: "pilot.Cap", attributes: { code: 75 })
    error = described_class.new(stop, DSPyRb::Spend.new(unrecorded: 1, request: 4))

    expect(
      [
        error.python_class,
        error.attributes,
        error.message
      ]
    ).to eq(["pilot.Cap", { code: 75 }, "stopped by the host: pilot.Cap"])
    expect([error.spend.unrecorded, error.spend.request]).to eq([1, 4])
  end
end

RSpec.describe DSPyRb::DSPyError, "for a failure" do
  def failure(*ancestry, retryable: false) = DSPyRb::Wire::Failure.new(ancestry:, message: "it broke", retryable:)

  def spend = DSPyRb::Spend.new

  it "is the most specific class declared for the failure's ancestry, with DSPy's own account" do
    error = described_class.for(failure("LMAuthError", "LMProviderError", "LMError", "DSPyError", "Exception"), spend)

    expect(error).to be_a(DSPyRb::LMAuthError)
    expect([error.python_class, error.message, error.retryable]).to eq(["LMAuthError", "LMAuthError: it broke", false])
  end

  it "takes the nearest declared ancestor of a class Ruby does not declare" do
    error = described_class.for(failure("PilotLimit", "LMRateLimitError", "LMProviderError", retryable: true), spend)

    expect([error.class, error.ancestry.first, error.retryable]).to eq([DSPyRb::LMRateLimitError, "PilotLimit", true])
  end

  it "is a DSPyError for an exception outside DSPy's tree, or one Ruby could not name as a constant" do
    ancestries = [%w[KeyError LookupError Exception], %w[error OSError Exception], %w[_Private Exception]]

    expect(ancestries.map { described_class.for(failure(*_1), spend) }).to all(be_instance_of(described_class))
  end
end

RSpec.describe DSPyRb::Error, ".of a reply" do
  def failed
    DSPyRb::Wire::Failed.new(id: 3, error: { ancestry: %w[LMAuthError Exception], message: "no", retryable: false })
  end

  it "is the error each reply other than the one asked for stands for, with what its request spent" do
    spend = DSPyRb::Spend.new(running: 2, request: 3)

    expect([described_class.of(failed, spend).class, described_class.of(failed, spend).spend.running])
      .to eq([DSPyRb::LMAuthError, 2])
    expect(described_class.of(DSPyRb::Wire::Cancelled.new(id: 3), spend)).to be_a(DSPyRb::Cancelled)
    expect(described_class.of(DSPyRb::Wire::Refused.new(id: 3, reason: "no"))).to be_a(DSPyRb::Refused)
  end
end

RSpec.describe DSPyRb::Permanent do
  it "tags the errors that would recur on every call" do
    permanent = DSPyRb.constants.map { DSPyRb.const_get(_1) }.select { _1.is_a?(Class) && _1 < described_class }

    expect(permanent.map(&:name).sort).to eq(
      %w[
        DSPyRb::LMAuthError
        DSPyRb::LMBillingError
        DSPyRb::LMConfigurationError
        DSPyRb::LMNotConfiguredError
        DSPyRb::LMUnsupportedFeatureError
        DSPyRb::LMUnsupportedModelError
      ]
    )
  end
end

RSpec.describe DSPyRb::DSPyError, "and DSPy's tree" do
  it "mirrors DSPy's own tree, each class under the parent it has there" do
    tree = <<~PYTHON
      import inspect, json
      import dspy.utils.exceptions as errors
      classes = (value for value in vars(errors).values() if inspect.isclass(value))
      print(json.dumps({c.__name__: c.__base__.__name__ for c in classes if issubclass(c, errors.DSPyError) and c is not errors.DSPyError}))
    PYTHON
    python, status = Open3.capture2(DSPyRb::Setup::Environment.python, "-I", "-c", tree)
    ruby = DSPyRb.constants.map { DSPyRb.const_get(_1) }.select { _1.is_a?(Class) && _1 < described_class }

    expect(status).to be_success
    expect(ruby.to_h { [_1.name.delete_prefix("DSPyRb::"), _1.superclass.name.delete_prefix("DSPyRb::")] })
      .to eq(JSON.parse(python))
  end
end
