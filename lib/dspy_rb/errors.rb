# frozen_string_literal: true

module DSPyRb
  # Every error dspy-rb raises.
  class Error < StandardError
    # A value's class as a message names it, with its article ("an Integer", "a Hash"), never the value itself; nil,
    # true and false, each its class's one value, by name.
    def self.class_of(value)
      return value.inspect if value.nil? || value.equal?(true) || value.equal?(false)

      name = value.class.name || value.class.inspect

      "#{name.match?(/\A[AEIOU]/) ? "an" : "a"} #{name}"
    end
  end

  # The Python environment is missing or does not match this gem.
  class SetupError < Error; end

  # An error raised for one request: what it spent, as far as Ruby knows, and its id once it had one.
  class RequestError < Error
    attr_reader :spend, :request

    # Exception takes its message as it is made.
    def initialize(message, spend, request = nil)
      @spend = spend
      @request = request
      super(message)
    end
  end

  # Python refused a request; nothing ran.
  class Refused < RequestError; end

  # The Python process was lost, or wrote nothing for a whole window.
  class Unavailable < RequestError; end

  # A line of Python's that breaks the wire, named by where; it fails only the request it belongs to.
  class Malformed < RequestError; end

  # A host's stop, raised by the outermost program call.
  class Stopped < RequestError
    attr_reader :stop

    # Exception takes its message as it is made.
    def initialize(stop, spend, request = nil)
      @stop = stop
      super("stopped by the host: #{stop.python_class}", spend, request)
    end

    def python_class
      stop.python_class
    end

    # Dry::Struct#attributes is the struct's own hash, so the stop's field is read by its key.
    def attributes
      stop[:attributes]
    end
  end

  # An error that would recur on every call, so a driver stops on it.
  module Permanent; end

  # A request Python answered as cancelled: the request whose callback it served was cancelled or had answered.
  class Cancelled < RequestError
    # Exception takes its message as it is made.
    def initialize(spend, request = nil)
      super("cancelled: the request it was made within had stopped", spend, request)
    end
  end

  # An error Python raised in a request.
  class DSPyError < RequestError
    attr_reader :failure

    # Exception takes its message as it is made.
    def initialize(failure, spend, request = nil)
      @failure = failure
      super(account, spend, request)
    end

    def python_class
      failure.ancestry.first
    end

    def ancestry
      failure.ancestry
    end

    def retryable
      failure.retryable
    end

    # A Python class's name is a Ruby constant's only when it starts with a capital (zlib.error, _Private are not).
    CONSTANT = /\A[A-Z]\w*\z/

    def self.for(failure, spend, request = nil)
      name = failure.ancestry.find { declared?(_1) }

      (name ? DSPyRb.const_get(name, false) : self).new(failure, spend, request)
    end

    def self.declared?(name)
      name.match?(CONSTANT) && DSPyRb.const_defined?(name, false) && DSPyRb.const_get(name, false) <= self
    end

    private

    # DSPy's own account, as Python scrubbed it.
    def account
      "#{python_class}: #{failure.message}"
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
  class LMUnsupportedFeatureError < LMError; include Permanent; end

  # Python cuts DSPy's account of a missing key before the key's name (python/dspy_rb/server/facts.py, scrub), so the
  # gem says where the key goes.
  class LMNotConfiguredError < LMConfigurationError
    # The variables DSPy 3.5.0 reads a key from, by the model's prefix: dspy/clients/engines/lm15_engine.py:62-74 and
    # dspy/_vendor/lm15/router.py:1255-1258 route it; dspy/_vendor/lm15/access.py:76, 132, 164 and 186 name them.
    VARIABLES = {
      "openai" => "OPENAI_API_KEY",
      "anthropic" => "ANTHROPIC_API_KEY",
      "gemini" => "GEMINI_API_KEY or GOOGLE_API_KEY"
    }.freeze

    # A missing key, and only that, as Python cuts it: DSPy's "[openai/gpt-4.1-mini] no API key found for provider ..."
    # (dspy/utils/exceptions.py:46, dspy/_vendor/lm15/router.py:1063-1068).
    MISSING_KEY = %r{\A\[(?:(?<provider>[^/\]]+)/)?[^\]]*\] no \[cut\]\z}

    private

    # A host's Python reads its own environment, never DSPyRb.config.env.
    def account
      missing = failure.message.match(MISSING_KEY)

      return super unless missing && DSPyRb.config.attach.nil?

      "#{super} (set #{VARIABLES.fetch(missing[:provider], "the provider's key")} in DSPyRb.config.env)"
    end
  end
end
