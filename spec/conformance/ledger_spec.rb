# frozen_string_literal: true

require_relative "../support/conformance/conformance"
require_relative "../support/conformance/ledger"

RSpec.shared_context "with five calls under a ledger" do
  # luna's price for the stand-in's 40 tokens in and 8 out, by the run's table.
  let(:price) { ((40 * 0.10) + (8 * 0.50)) / 1_000_000.0 }

  # Five calls on `model` under the ledger: why it stopped, the requests the provider saw, and what it counted.
  def spend(ledger, model)
    lm = DSPyRb::LM[model, api_base: "#{Support.provider}/v1", cache: false, num_retries: 0]

    Support.script({ fields: { answer: "Paris" } })

    reason = catch(described_class::STOP) do
      DSPyRb.context(lm:, on_call: ledger) { 5.times { DSPyRb::Predict["question -> answer"].call(question: "?") } }

      nil
    end

    [reason, Support.recorded.size, ledger.spent]
  end
end

RSpec.describe Conformance::Ledger, "under its cap", :python do
  include_context "with five calls under a ledger"

  it "stops the run once the next call could pass the cap" do
    reason, made, spent = spend(described_class.new(cap: 2.5 * price), "openai/gpt-6-luna")

    expect([made, spent]).to eq([2, 2 * price])
    expect(reason).to start_with("the calls in flight could pass the $0.00 cap")
  end

  it "reserves a dearest call for each that may be in flight at once, so threads cannot pass the cap" do
    reason, made, spent = spend(described_class.new(cap: 4.5 * price, at_once: 3), "openai/gpt-6-luna")

    expect([reason.nil?, made, spent]).to eq([false, 2, 2 * price])
  end
end

RSpec.describe Conformance::Ledger, "pricing the stand-in's calls", :python do
  include_context "with five calls under a ledger"

  it "stops at a call whose model the run's table lacks, counting it as no spend" do
    reason, made, spent = spend(described_class.new(prices: {}), "openai/gpt-6-luna")

    expect([reason, made, spent]).to eq(["a call to openai/gpt-6-luna has no known price", 1, 0.0])
  end

  it "stops at a call DSPy gives no cost, though the table prices its model, counting it as no spend" do
    ledger = described_class.new(prices: { "openai/gpt-unpriced" => [0.15, 0.60] })

    expect(spend(ledger, "openai/gpt-unpriced")).to eq(["a call to openai/gpt-unpriced has no known price", 1, 0.0])
  end
end

RSpec.describe Conformance::Ledger, "once stopped" do
  let(:ledger) { described_class.new(prices: { "openai/priced" => [0.15, 0.60] }) }

  let(:usage) do
    { prompt_tokens: 40, completion_tokens: 8, cached_tokens: 0, cache_creation_tokens: 0, reasoning_tokens: 0 }
  end

  let(:priced) { DSPyRb::Call.new(Support.model_call({}).merge(model: "openai/priced", usage:, cost: 0.0)) }

  let(:unpriced) { DSPyRb::Call.new(Support.model_call({}).merge(model: "openai/unpriced")) }

  def reported(call)
    catch(described_class::STOP) { ledger.call(call) }
  end

  it "stops at every call after, and counts a priced one's spend all the same" do
    reasons = [unpriced, priced].map { reported(_1) }

    expect(reasons).to eq(["a call to openai/unpriced has no known price"] * 2)
    expect(ledger.spent).to eq(((40 * 0.15) + (8 * 0.60)) / 1_000_000.0)
  end

  it "raises Over at a call reported on another thread, having counted it, and throws at the next on its own" do
    reported(unpriced)

    expect { quietly { ledger.call(priced) }.join(2) }
      .to raise_error(described_class::Over, "a call to openai/unpriced has no known price")

    expect([ledger.spent.positive?, reported(priced)]).to eq([true, "a call to openai/unpriced has no known price"])
  end
end

RSpec.describe Conformance::Ledger, "as the run's gate" do
  it "lets every call go until stopped, then refuses each, so none goes out after a stop" do
    ledger = described_class.new(prices: {})
    let_go = ledger.gate(nil)

    catch(described_class::STOP) { ledger.call(DSPyRb::Call.new(Support.model_call({}).merge(model: "openai/unpriced"))) }

    expect(let_go).to be_nil
    expect { ledger.gate(nil) }.to raise_error(described_class::Over, "a call to openai/unpriced has no known price")
  end
end

RSpec.describe Conformance::Ledger, "capping a block" do
  let(:ledger) { described_class.new(prices: { "openai/priced" => [0.15, 0.60] }) }

  let(:unpriced) { DSPyRb::Call.new(Support.model_call({}).merge(model: "openai/unpriced")) }

  let(:reason) { "a call to openai/unpriced has no known price" }

  it "gives the reason a throw on its own thread carried" do
    expect(ledger.capped { ledger.call(unpriced) && :ran }).to eq(reason)
  end

  it "gives the reason Over carried from another thread" do
    expect(ledger.capped { quietly { ledger.call(unpriced) }.join(2) && :ran }).to eq(reason)
  end

  it "gives the reason though the block rescued Over and ended, and nil when the ledger never stopped" do
    rescued = ledger.capped do
      quietly { ledger.call(unpriced) }.join(2)
    rescue described_class::Over
      :ran
    end

    expect([described_class.new.capped { :ran }, rescued]).to eq([nil, reason])
  end
end

RSpec.describe Conformance::Ledger, "capping an evaluate of a Module", :python do
  include_context "with five calls under a ledger"
  include Support::Programs

  it "stops it by Over, every call reported off its thread, with no request past the cap" do
    ledger = described_class.new(cap: 6.5 * price, at_once: 2)
    lm = DSPyRb::LM["openai/gpt-6-luna", api_base: "#{Support.provider}/v1", cache: false, num_retries: 0]
    devset = Array.new(10) { DSPyRb::Example[question: "q#{_1}", answer: "Paris"].with_inputs(:question) }
    evaluate = DSPyRb::Evaluate[devset:, metric: ->(_example, _prediction) { true }, num_threads: 2]

    answering = program do
      def forward(question:)
        @answer.call(question:)
      end
    end

    Support.script({ fields: { answer: "Paris" } })

    reason = ledger.capped { DSPyRb.context(lm:, on_call: ledger) { evaluate.call(answering) } }

    sleep 0.5

    expect(reason).to start_with("the calls in flight could pass the $0.00 cap")
    expect(Support.recorded.size).to be_between(5, 6)
  end
end

RSpec.describe Conformance::Ledger, "at a failed call" do
  let(:ledger) { described_class.new(prices: { "openai/priced" => [0.15, 0.60] }) }

  let(:none) do
    { prompt_tokens: 0, completion_tokens: 0, cached_tokens: 0, cache_creation_tokens: 0, reasoning_tokens: 0 }
  end

  # A call on openai/priced that failed with a provider's error `name`, and any usage.
  def failed(name, retryable:, usage: nil)
    error = { ancestry: [name, "LMProviderError", "Exception"], message: "No credits remaining.", retryable: }

    DSPyRb::Call.new(Support.model_call({}).merge(model: "openai/priced", outcome: "failed", error:, usage:).compact)
  end

  it "counts a provider's refusal as no spend, with no usage or none counted, and goes on" do
    refusals = [
      failed("LMBillingError", retryable: false),
      failed("LMAuthError", retryable: false, usage: none)
    ]

    expect([*refusals.map { ledger.call(_1) }, ledger.stopped, ledger.spent]).to eq([nil, nil, nil, 0.0])
  end

  it "stops at a failure that may have billed, one DSPy would retry or one from a reply it was sent, naming it" do
    billed = [
      failed("LMTimeoutError", retryable: true),
      failed("LMInvalidRequestError", retryable: false)
    ]

    reasons = billed.map { |call| catch(described_class::STOP) { described_class.new.call(call) } }
    failure = "a call to openai/priced failed: %s: No credits remaining."
    named = %w[LMTimeoutError LMInvalidRequestError].map { format(failure, _1) }

    expect(reasons).to eq(named)
  end
end

RSpec.describe Conformance::Ledger, "at a refusal for credit" do
  let(:ledger) { described_class.new }

  # A refusal of `kind` on `model`, saying `message` as the gem carries it.
  def refused(model, message, kind = "LMAuthError")
    error = { ancestry: [kind, "LMProviderError", "Exception"], message: "[#{model}] #{message}", retryable: false }

    DSPyRb::Call.new(Support.model_call({}).merge(model:, outcome: "failed", error:))
  end

  it "owes Gemini's balance and Anthropic's spent credit, as they refuse, and never a wrong key, billing nothing" do
    calls = [
      refused("openai/priced", "Incorrect API key provided."),
      refused("gemini/priced", "Your billing account has an outstanding balance."),
      refused("anthropic/priced", "Your credit balance is too low.", "LMInvalidRequestError")
    ]

    calls.each { ledger.call(_1) }

    expect([ledger.owed.keys, ledger.stopped, ledger.spent]).to eq([%w[gemini/priced anthropic/priced], nil, 0.0])
  end

  it "never owes a provider at a reply it served, though its error names a quota, and stops" do
    ledger.capped { ledger.call(refused("openai/priced", "Rate limit reached; quota resets.", "LMRateLimitError")) }

    expect([ledger.owed, ledger.stopped]).to match([{}, start_with("a call to openai/priced failed: LMRateLimitError")])
  end
end
