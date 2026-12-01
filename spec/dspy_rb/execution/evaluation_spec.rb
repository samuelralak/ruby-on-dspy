# frozen_string_literal: true

RSpec.describe DSPyRb::Execution::Evaluation, "on a host" do
  include Support::EvaluatingHost

  it "sends a Ruby metric by its name and parameters, for Python's stand-in to take what the metric takes" do
    options = DSPyRb::Wire::EvaluateOptions.new({})
    overrides = DSPyRb::Wire::EvaluateOverrides.new({})

    described_class.new(method(:scored), devset:).evaluate(predict, predict.predictor, options, overrides)

    expect(asked("evaluate").first[:metric])
      .to eq(ruby: "scored", parameters: [{ kind: "req", name: "example" }, { kind: "req", name: "prediction" }])
  end
end
