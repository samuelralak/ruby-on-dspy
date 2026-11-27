# frozen_string_literal: true

module DSPyRb
  # DSPy's Evaluate: DSPyRb::Evaluate[devset:, metric:, num_threads: 8].call(program), run by DSPy in Python.
  class Evaluate
    extend Dry::Initializer

    param :devset, Wire::Types::Strict::Array.of(Wire::Types.Instance(Values::Example)), reader: :private
    param :metric, Wire::Types.Interface(:call).optional, reader: :private
    param :options, Wire::Types.Instance(Wire::EvaluateOptions), reader: :private

    # Each of DSPy's options by its name; nil leaves DSPy's default.
    def self.[](devset:, metric: nil, **options) = new(devset, metric, Wire::EvaluateOptions.new(options.compact))

    # DSPy's EvaluationResult for a DSPyRb::Predict, ChainOfThought or Module; DSPy applies the call's overrides.
    def call(program, metric: nil, devset: nil, **overrides)
      evaluation = Execution::Evaluation.new(metric || self.metric, devset: devset || self.devset)

      evaluation.evaluate(program, predictor(program), options, Wire::EvaluateOverrides.new(overrides.compact))
    end

    private

    # The description Python builds a predictor from; none for a Module, which Python calls back.
    def predictor(program)
      case program
      when Predict then program.predictor
      when Module then nil
      else raise ArgumentError, "Evaluate scores a DSPyRb::Predict, ChainOfThought or Module, not #{program.inspect}"
      end
    end
  end
end
