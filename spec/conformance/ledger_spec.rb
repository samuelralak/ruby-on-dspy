# frozen_string_literal: true

require_relative "../support/conformance/conformance"
require_relative "../support/conformance/ledger"

RSpec.shared_context "with five calls under a ledger" do
  # gpt-4o-mini's price for the stand-in's 40 tokens in and 8 out, by the run's table.
  let(:price) { ((40 * 0.15) + (8 * 0.60)) / 1_000_000.0 }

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
    reason, made, spent = spend(described_class.new(cap: 2.5 * price), "openai/gpt-4o-mini")

    expect([made, spent]).to eq([2, 2 * price])
    expect(reason).to start_with("the calls in flight could pass the $0.00 cap")
  end

  it "reserves a dearest call for each that may be in flight at once, so threads cannot pass the cap" do
    reason, made, spent = spend(described_class.new(cap: 4.5 * price, at_once: 3), "openai/gpt-4o-mini")

    expect([reason.nil?, made, spent]).to eq([false, 2, 2 * price])
  end
end

RSpec.describe Conformance::Ledger, "pricing the stand-in's calls", :python do
  include_context "with five calls under a ledger"

  it "stops at a call whose model the run's table lacks, counting it as no spend" do
    reason, made, spent = spend(described_class.new(prices: {}), "openai/gpt-4o-mini")

    expect([reason, made, spent]).to eq(["a call to openai/gpt-4o-mini has no known price", 1, 0.0])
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

  it "counts a late call reported on a thread of its own, where it throws nothing, and stops at the next on its own" do
    reported(unpriced)

    late = Thread.new { ledger.call(priced) }

    expect { late.join(2) }.not_to raise_error
    expect([ledger.spent.positive?, reported(priced)]).to eq([true, "a call to openai/unpriced has no known price"])
  end
end

RSpec.describe Conformance::Ledger, "at a failed call" do
  let(:ledger) { described_class.new(prices: { "openai/priced" => [0.15, 0.60] }) }

  let(:refused) do
    error = { ancestry: %w[RateLimitError Exception], message: "You have no credits remaining.", retryable: false }

    DSPyRb::Call.new(Support.model_call({}).merge(model: "openai/priced", outcome: "failed", error:))
  end

  it "stops naming its failure, the real cause, not an unknown price, and counts it as no spend" do
    reason = "a call to openai/priced failed: RateLimitError: You have no credits remaining."

    expect([catch(described_class::STOP) { ledger.call(refused) }, ledger.spent]).to eq([reason, 0.0])
  end
end
