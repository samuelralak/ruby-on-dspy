# frozen_string_literal: true

module DSPyRb
  # Every error ruby-on-dspy raises.
  class Error < StandardError
    # A value's class with its article ("an Integer"), never the value; nil, true and false by name.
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

    def initialize(message, spend, request = nil)
      @spend = spend
      @request = request
      super(message)
    end
  end

  # Python refused a request; nothing ran.
  class Refused < RequestError; end

  # DSPy gave state a Ruby program cannot hold, so nothing was applied; `spend` says what a compile that ran cost.
  class StateError < RequestError; end

  # A yes-or-no decision read bare, which ends the request it is read in, since DSPy would score a metric's as 0.
  class BareDecision < Error; end

  # The Python process was lost, or wrote nothing for a whole window.
  class Unavailable < RequestError; end

  # A line of Python's that breaks the wire, named by where; it fails only the request it belongs to.
  class Malformed < RequestError; end

  # A request Python answered as cancelled: the request whose callback it served was cancelled or had answered.
  class Cancelled < RequestError
    def initialize(spend, request = nil)
      super("cancelled: the request it was made within had stopped", spend, request)
    end
  end

  # An error Python raised in a request.
  class DSPyError < RequestError
    attr_reader :failure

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
  class LMAuthError < LMProviderError; end
  class LMBillingError < LMProviderError; end
  class LMUnsupportedModelError < LMInvalidRequestError; end
  class LMConfigurationError < LMError; end
  class LMUnsupportedFeatureError < LMError; end

  # Python's scrub cuts DSPy's account of a missing key at "API key", so the gem says it plainly and where the key goes.
  class LMNotConfiguredError < LMConfigurationError
    # The variable DSPy 3.5.0 reads a key from, by provider (dspy/_vendor/lm15/access.py:76, 87, 132, 164, 186).
    VARIABLES = {
      "openai" => "OPENAI_API_KEY",
      "anthropic" => "ANTHROPIC_API_KEY",
      "gemini" => "GEMINI_API_KEY or GOOGLE_API_KEY",
      "typesafe" => "TYPESAFE_API_KEY"
    }.freeze

    # A missing key alone, as Python cuts DSPy's "[model] no API key found ..." (dspy/_vendor/lm15/router.py:1063-1068).
    MISSING_KEY = %r{\A\[(?:(?<provider>[^/:\]]+)[/:])?(?:\[redacted\]|[^\]])*\] no \[cut\]\z}

    private

    def account
      missing = failure.message.match(MISSING_KEY)

      return super unless missing

      variable = VARIABLES.fetch(missing[:provider], "the provider's key")

      "#{super.delete_suffix("[cut]")}API key (set #{variable} in your environment or in DSPyRb.config.env)"
    end
  end
end
