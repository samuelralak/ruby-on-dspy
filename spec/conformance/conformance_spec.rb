# frozen_string_literal: true

require_relative "../parity/golden"
require_relative "conformance"
require_relative "harness"

RSpec.describe "Conformance with DSPy's own docs examples" do
  before(:all) { Conformance::Harness.start }

  after(:all) { Conformance::Harness.stop }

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
        golden = Parity::Golden.for(kase, ruby[:requests], Conformance::Harness::GOLDEN)

        expect(Parity::Golden.bodies(ruby[:requests])).to eq(golden)
      end
    end
  end
end

RSpec.describe "The reference that runs DSPy's docs code" do
  before(:all) { Conformance::Harness.start }

  after(:all) { Conformance::Harness.stop }

  it "runs it offline, an LM a docs block makes taking the stand-in's address with DSPy's cache and retries off" do
    Support.script({ text: "Paris." })

    answer = Conformance::Harness.probe(<<~PYTHON, %w[offline made answer])
      import os

      names = ["LITELLM_OFFLINE_MODE", "LITELLM_LOCAL_MODEL_COST_MAP", "LITELLM_LOCAL_ANTHROPIC_BETA_HEADERS"]
      offline = {name: os.environ.get(name) for name in [*names, "HF_HUB_OFFLINE", "HF_DATASETS_OFFLINE"]}
      lm = dspy.LM("anthropic/claude-haiku-5-5")
      made = [lm.kwargs["api_base"], lm.cache, lm.num_retries]
      answer = lm("Capital of France?")
    PYTHON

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
