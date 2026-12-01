# frozen_string_literal: true

require "securerandom"
require_relative "../../../support/docs/run"

RSpec.describe "docs/examples/hooks/cached_repeat.rb", :python do
  # The page's budget, built from its plain form and each case's change, in a module of its own.
  let(:job_budget) do
    wrap = Module.new

    %w[plain_budget candidates charge cached_repeat].each do |part|
      load(File.join(Docs::Run::EXAMPLES, "hooks", "#{part}.rb"), wrap)
    end

    wrap::JobBudget
  end

  before { script({ fields: { answer: "Paris" } }) }

  it "leaves what is left unchanged by a cached repeat, though DSPy gives it the cost of the call it repeats" do
    budget = job_budget.new(limit: BigDecimal("0.05"))
    cached = DSPyRb::LM["openai/gpt-4.1-mini", api_base: "#{Support.provider}/v1", model_type: "chat", num_retries: 0]
    question = "Capital of #{SecureRandom.uuid}?"

    lefts = Array.new(2) do
      DSPyRb.context(lm: cached, before_call: budget.method(:reserve), on_call: budget.method(:settle)) do
        DSPyRb::Predict["question -> answer"].call(question:)
      end

      budget.left
    end

    expect([lefts.first < BigDecimal("0.05"), lefts.last]).to eq([true, lefts.first])
  end
end
