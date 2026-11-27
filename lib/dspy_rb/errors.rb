# frozen_string_literal: true

module DSPyRb
  # Every error dspy-rb raises.
  class Error < StandardError
    # The error a reply other than the one asked for stands for, with what its request spent.
    def self.of(reply, spend = nil)
      case reply
      when Wire::Failed then DSPyError.for(reply.error, spend)
      when Wire::Stopped then Stopped.new(reply.stop, spend)
      when Wire::Cancelled then Cancelled.new(spend)
      when Wire::Refused then Refused.new(reply.reason)
      else Error.new("an unexpected #{reply.kind} reply")
      end
    end
  end

  # The Python environment is missing or does not match this gem.
  class SetupError < Error; end

  # Python refused a request; nothing ran.
  class Refused < Error; end

  # The Python process was lost, or missed a reply's window.
  class Unavailable < Error; end

  # A line of Python's that breaks the wire, named by where; it fails only the request it belongs to.
  class Malformed < Error; end

  # A host's stop, raised by the outermost program call.
  class Stopped < Error
    attr_reader :stop, :spend

    # Exception takes its message as it is made.
    def initialize(stop, spend)
      @stop = stop
      @spend = spend
      super("stopped by the host: #{stop.python_class}")
    end

    def python_class = stop.python_class

    # Dry::Struct#attributes is the struct's own hash, so the stop's field is read by its key.
    def attributes = stop[:attributes]
  end

  # An error that would recur on every call, so a driver stops on it.
  module Permanent; end

  # A request Python answered as cancelled: the request whose callback it served was cancelled or had answered.
  class Cancelled < Error
    attr_reader :spend

    # Exception takes its message as it is made.
    def initialize(spend)
      @spend = spend
      super("cancelled: the request it was made within had stopped")
    end
  end

  # An error Python raised in a request.
  class DSPyError < Error
    attr_reader :failure, :spend

    # Exception takes its message as it is made.
    def initialize(failure, spend)
      @failure = failure
      @spend = spend
      super("#{python_class}: #{failure.message}")
    end

    def python_class = failure.ancestry.first

    def ancestry = failure.ancestry

    def retryable = failure.retryable

    # A Python class's name is a Ruby constant's only when it starts with a capital (zlib.error, _Private are not).
    CONSTANT = /\A[A-Z]\w*\z/

    def self.for(failure, spend)
      name = failure.ancestry.find { declared?(_1) }

      (name ? DSPyRb.const_get(name, false) : self).new(failure, spend)
    end

    def self.declared?(name)
      name.match?(CONSTANT) && DSPyRb.const_defined?(name, false) && DSPyRb.const_get(name, false) <= self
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
