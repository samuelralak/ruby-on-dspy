# frozen_string_literal: true

require_relative "../support/comparison/golden"
require_relative "../support/conformance/conformance"
require_relative "../support/conformance/harness"

RSpec.shared_context "with the harness running" do
  before(:all) { Conformance::Harness.start }

  after(:all) { Conformance::Harness.stop }
end

RSpec.describe "Conformance with DSPy's own docs examples" do
  include_context "with the harness running"

  Conformance::CASES.each do |kase|
    it "runs #{kase.example} as DSPy's docs code does, byte for byte, with its outcomes" do
      expect(Conformance::Fixtures.missing(kase)).to eq([]), "run `bundle exec rake conformance:fetch` first"

      python = Conformance::Harness.python(kase)
      ruby = Conformance::Harness.ruby(kase)

      expect(ruby[:requests]).to eq(python[:requests])
      expect(ruby[:outcomes]).to eq(python[:outcomes])

      # Each block's error, whatever the case shows, is compared; those the case expects are what conformance:live
      # passes.
      expect(ruby[:raised]).to eq(python[:raised])
      expect(ruby[:raised].to_h { [_1["block"], _1["class"]] }).to eq(kase.raises)

      # conformance:live runs each case that calls a model, and only those.
      expect(kase.live).to eq(ruby[:requests].any?)

      # A case that calls no model has no bodies to keep, and one that reads fetched data keeps none: its bodies hold
      # that data, which is never committed.
      if ruby[:requests].any? && kase.data.empty?
        golden = Comparison::Golden.for(kase, ruby[:requests], Conformance::Harness::GOLDEN)

        expect(Comparison::Golden.bodies(ruby[:requests])).to eq(golden)
      end
    end
  end
end

RSpec.describe "The reference that runs DSPy's docs code" do
  include_context "with the harness running"

  it "runs it offline, an LM a docs block makes taking the stand-in's address with DSPy's cache and retries off" do
    Support.script({ text: "Paris." })

    code = <<~PYTHON
      import os

      names = ["LITELLM_OFFLINE_MODE", "LITELLM_LOCAL_MODEL_COST_MAP", "LITELLM_LOCAL_ANTHROPIC_BETA_HEADERS"]
      offline = {name: os.environ.get(name) for name in [*names, "HF_HUB_OFFLINE", "HF_DATASETS_OFFLINE"]}
      lm = dspy.LM("anthropic/claude-haiku-5-5")
      made = [lm.kwargs["api_base"], lm.cache, lm.num_retries]
      answer = lm("Capital of France?")
    PYTHON

    answer = Conformance::Harness.probe([code], %w[offline made answer])

    offline = {
      "LITELLM_OFFLINE_MODE" => "true",
      "LITELLM_LOCAL_MODEL_COST_MAP" => "True",
      "LITELLM_LOCAL_ANTHROPIC_BETA_HEADERS" => "True",
      "HF_HUB_OFFLINE" => "1",
      "HF_DATASETS_OFFLINE" => "1"
    }

    expect(answer).to eq(
      "outcomes" => { "offline" => offline, "made" => [Support.provider, false, 0], "answer" => ["Paris."] },
      "raised" => []
    )
    expect(Support.recorded.map { _1["path"] }).to eq(["/messages"])
  end
end

RSpec.describe "The reference's account of a docs block's error" do
  include_context "with the harness running"

  it "gives each error a block raises by its block and class, with its message where it came out of DSPy's code" do
    answer = Conformance::Harness.probe(["1 / 0", 'dspy.Predict("not a signature")'], [])
    message = "Invalid signature format: 'not a signature', must contain exactly one '->'."

    expect(answer["raised"]).to eq(
      [
        { "block" => "given", "class" => "ZeroDivisionError" },
        { "block" => "given", "class" => "ValueError", "message" => message }
      ]
    )
  end
end
