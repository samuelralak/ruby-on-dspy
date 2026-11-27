# frozen_string_literal: true

module DSPyRb
  # An error that would recur on every call, so a driver stops on it.
  module Permanent; end

  # An error Python raised in a request.
  class DSPyError < Error
    attr_reader :failure, :calls, :unrecorded

    # Exception takes its message as it is made.
    def initialize(failure, calls, unrecorded = 0)
      @failure = failure
      @calls = calls.freeze
      @unrecorded = unrecorded
      super("#{python_class}: #{failure.message}")
    end

    def python_class = failure.ancestry.first

    def ancestry = failure.ancestry

    def retryable = failure.retryable

    def self.for(failure, calls, unrecorded = 0)
      name = failure.ancestry.find { DSPyRb.const_defined?(_1, false) && DSPyRb.const_get(_1, false) <= DSPyError }

      (name ? DSPyRb.const_get(name, false) : self).new(failure, calls, unrecorded)
    end
  end

  # DSPy 3.5.0's errors, each under its DSPy parent (dspy/utils/exceptions.py).
  class LMError < DSPyError; end
  class AdapterParseError < DSPyError; end
  class LMTransportError < LMError; end
  class LMLockTimeoutError < LMError; end
  class LMCollectionLimitError < LMError; end
  class LMProviderError < LMError; end
  class LMUnexpectedError < LMError; end
  class LMStreamAssemblyError < LMUnexpectedError; end
  class LMRateLimitError < LMProviderError; end
  class LMTimeoutError < LMProviderError; end
  class LMServerError < LMProviderError; end
  class LMInvalidRequestError < LMProviderError; end
  class ContextWindowExceededError < LMInvalidRequestError; end

  class LMAuthError < LMProviderError; include Permanent; end
  class LMBillingError < LMProviderError; include Permanent; end
  class LMUnsupportedModelError < LMInvalidRequestError; include Permanent; end
  class LMConfigurationError < LMError; include Permanent; end
  class LMNotConfiguredError < LMConfigurationError; end
  class LMUnsupportedFeatureError < LMError; include Permanent; end
end
