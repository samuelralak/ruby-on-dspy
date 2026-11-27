# frozen_string_literal: true

require "open3"

RSpec.describe DSPyRb::DSPyError, "for a failure" do
  def failure(*ancestry, retryable: false) = DSPyRb::Wire::Failure.new(ancestry:, message: "it broke", retryable:)

  it "is the most specific class declared for the failure's ancestry, with DSPy's own account" do
    error = described_class.for(failure("LMAuthError", "LMProviderError", "LMError", "DSPyError", "Exception"), [])

    expect(error).to be_a(DSPyRb::LMAuthError)
    expect([error.python_class, error.message, error.retryable]).to eq(["LMAuthError", "LMAuthError: it broke", false])
  end

  it "takes the nearest declared ancestor of a class Ruby does not declare" do
    error = described_class.for(failure("PilotLimit", "LMRateLimitError", "LMProviderError", retryable: true), [])

    expect([error.class, error.ancestry.first, error.retryable]).to eq([DSPyRb::LMRateLimitError, "PilotLimit", true])
  end

  it "is a DSPyError for an exception outside DSPy's tree" do
    expect(described_class.for(failure("KeyError", "LookupError", "Exception"), [])).to be_instance_of(described_class)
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
