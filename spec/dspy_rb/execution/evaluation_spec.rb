# frozen_string_literal: true

RSpec.describe DSPyRb::Execution::Evaluation, "on a host" do
  include Support::EvaluatingHost

  it "names each Ruby metric as Python names its counterpart, an object of a class with no name by that class" do
    anonymous = Class.new do
      def call(*)
        1
      end
    end.new
    options = DSPyRb::Wire::EvaluateOptions.new({})
    overrides = DSPyRb::Wire::EvaluateOverrides.new({})

    [method(:scored), ->(*) { 1 }, anonymous].each do |metric|
      described_class.new(metric, devset:).evaluate(predict, predict.predictor, options, overrides)
    end

    expect(asked("evaluate").map { _1[:metric][:ruby] }).to eq(["scored", "<lambda>", anonymous.class.inspect])
  end
end
