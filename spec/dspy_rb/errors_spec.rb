# frozen_string_literal: true

require "open3"

RSpec.describe DSPyRb::Error do
  it "is the base of every error the gem raises, itself a StandardError" do
    errors = [
      DSPyRb::SetupError,
      DSPyRb::RequestError,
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

RSpec.describe DSPyRb::Error, "naming a value's class" do
  it "names it with its article, and nil, true and false, each its class's one value, by name" do
    expect([1, {}, nil, true, false].map { described_class.class_of(_1) })
      .to eq(["an Integer", "a Hash", "nil", "true", "false"])
  end
end

RSpec.describe DSPyRb::Error, "for an argument the gem refuses" do
  # A failure names only the refusals that show the key, never the key.
  it "is the gem's own, and never shows the value given, in its message, a cause, its full message or its inspect" do
    raised = Support::Refusals::ALL.to_h do |label, refusal|
      refusal.call

      [label, nil]
    rescue StandardError => e
      [label, e]
    end

    expect(raised.reject { _2.is_a?(described_class) }.keys).to eq([])

    shown = raised.select { |_, error| Support::Refusals.printed(error).any? { _1.include?(Support::Refusals::KEY) } }

    expect(shown.keys).to eq([])
  end
end

RSpec.describe DSPyRb::RequestError do
  it "is the base of every error raised for a request, each carrying what it spent and its request" do
    spend = DSPyRb::Spend.new(unrecorded: 1)
    stop = DSPyRb::Wire::Stop.new(python_class: "Cap", attributes: {})
    failure = DSPyRb::Wire::Failure.new(ancestry: %w[KeyError], message: "m", retryable: false)

    errors = [
      DSPyRb::Refused.new("r", spend, 2),
      DSPyRb::Unavailable.new("u", spend, 2),
      DSPyRb::Malformed.new("m", spend, 2),
      DSPyRb::Stopped.new(stop, spend, 2),
      DSPyRb::Cancelled.new(spend, 2),
      DSPyRb::DSPyError.for(failure, spend, 2)
    ]

    expect(errors).to all(be_a(described_class).and(have_attributes(spend:, request: 2)))
  end
end

RSpec.describe DSPyRb::Stopped do
  it "carries the host's class and attributes, its request and what was spent before it" do
    stop = DSPyRb::Wire::Stop.new(python_class: "pilot.Cap", attributes: { code: 75 })
    error = described_class.new(stop, DSPyRb::Spend.new(unrecorded: 1), 4)

    expect(
      [
        error.python_class,
        error.attributes,
        error.message
      ]
    ).to eq(["pilot.Cap", { code: 75 }, "stopped by the host: pilot.Cap"])
    expect([error.spend.unrecorded, error.request]).to eq([1, 4])
  end
end

RSpec.describe DSPyRb::DSPyError, "for a failure" do
  def failure(*ancestry, retryable: false)
    DSPyRb::Wire::Failure.new(ancestry:, message: "it broke", retryable:)
  end

  def spend
    DSPyRb::Spend.new
  end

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

RSpec.shared_context "with LMNotConfiguredErrors as Python sends them" do
  def raised(message)
    ancestry = %w[LMNotConfiguredError LMConfigurationError LMError DSPyError Exception]

    DSPyRb::DSPyError.for(DSPyRb::Wire::Failure.new(ancestry:, message:, retryable: false), DSPyRb::Spend.new)
  end
end

RSpec.describe DSPyRb::LMNotConfiguredError, "for a missing key" do
  include_context "with LMNotConfiguredErrors as Python sends them"

  it "follows DSPy's account with the variable DSPy reads the model's key from, by its provider" do
    variables = {
      "openai/gpt-4.1-mini" => "OPENAI_API_KEY",
      "anthropic/claude-sonnet-4-5" => "ANTHROPIC_API_KEY",
      "gemini/gemini-2.5-flash" => "GEMINI_API_KEY or GOOGLE_API_KEY"
    }

    variables.each do |model, variable|
      expect(raised("[#{model}] no [cut]").message)
        .to eq("LMNotConfiguredError: [#{model}] no [cut] (set #{variable} in DSPyRb.config.env)")
    end
  end

  it "names DSPyRb.config.env alone where the provider's variable is not certain, keeping DSPy's account as it was" do
    error = raised("[groq/llama-3.1-8b-instant] no [cut]")

    expect(error.message)
      .to eq("LMNotConfiguredError: [groq/llama-3.1-8b-instant] no [cut] (set the provider's key in DSPyRb.config.env)")
    expect(error.failure.message).to eq("[groq/llama-3.1-8b-instant] no [cut]")
  end
end

RSpec.describe DSPyRb::LMNotConfiguredError, "for a missing key on a host" do
  include_context "with LMNotConfiguredErrors as Python sends them"

  it "adds nothing, since the host's own environment holds its keys" do
    saved = DSPyRb.config.attach

    DSPyRb.config.attach = "7,8"

    expect(raised("[openai/gpt-4.1-mini] no [cut]").message)
      .to eq("LMNotConfiguredError: [openai/gpt-4.1-mini] no [cut]")
  ensure
    DSPyRb.config.attach = saved
  end
end

RSpec.describe DSPyRb::LMNotConfiguredError, "for anything but a missing key" do
  include_context "with LMNotConfiguredErrors as Python sends them"

  # A missing LM on a host (dspy/primitives/facade.py:632), a door's unknown setting (dspy/_vendor/lm15/access.py:710)
  # and a client keyword in a request (dspy/_vendor/lm15/router.py:1343), each as Python cuts it.
  it "adds nothing to DSPy's account" do
    accounts = [
      "No LM is configured on the host. Use dspy.configure(lm=...).",
      "[openai/gpt-4.1-mini] openai: unknown setting(s) 'region'; this door takes no settings",
      "[openai/gpt-4.1-mini] '[cut]"
    ]

    expect(accounts.map { raised(_1).message }).to eq(accounts.map { "LMNotConfiguredError: #{_1}" })
  end
end

RSpec.describe DSPyRb::LMNotConfiguredError, "from a call DSPy finds no key for" do
  around do |example|
    shell = ENV.delete("OPENAI_API_KEY")

    # A key under a name DSPy does not read, which the error must never show.
    Support.fresh_python(lm: Support.openai, env: { "OPENAI_KEY" => Support::Refusals::KEY }, &example)
  ensure
    ENV["OPENAI_API_KEY"] = shell
  end

  it "keeps DSPy's account cut before the key, adds where the key goes, and shows no key-like value" do
    message = "LMNotConfiguredError: [openai/gpt-4.1-mini] no [cut] (set OPENAI_API_KEY in DSPyRb.config.env)"

    expect { DSPyRb::Predict["question -> answer"].call(question: "Hi") }
      .to raise_error(described_class) do |error|
        expect(Support::Refusals.printed(error)).to all(exclude(Support::Refusals::KEY))
        expect(error.message).not_to match(DSPyRb::Secrets::KEY_LIKE)
        expect(error.message).to eq(message)
      end
  end
end
