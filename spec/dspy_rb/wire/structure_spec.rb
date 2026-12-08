# frozen_string_literal: true

require "yaml"

RSpec.describe DSPyRb::Wire::Structure do
  it "keeps no hash from the process a struct was dumped in, a value's or a message's" do
    spend = DSPyRb::Spend.new(calls: [DSPyRb::Call.new(Support.model_call({}))])
    result = DSPyRb::EvaluationResult.new(score: 1, results: [], spend:).tap(&:hash)
    loaded = [Marshal.load(Marshal.dump(result)), YAML.unsafe_load(YAML.dump(result))]

    expect([*loaded, *loaded.map { _1.spend.calls.first }].map(&:instance_variables)).to all(eq([:@attributes]))
  end
end
