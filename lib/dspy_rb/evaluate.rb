# frozen_string_literal: true

module DSPyRb
  # DSPy's Evaluate: DSPyRb::Evaluate[devset:, metric:, num_threads: 8].call(program), run by DSPy in Python.
  class Evaluate
    extend Dry::Initializer

    param :devset, Values::Types::Examples, reader: :private
    param :metric, Execution::Evaluation::METRIC, reader: :private

    # As `[]` makes them; any other refused by the place alone.
    param :options,
          proc { |given| Wire::Departure.taken(Wire::Types.Instance(Wire::EvaluateOptions), given, "#{name}.new") },
          reader: :private

    # Each of DSPy's options by its name; nil leaves DSPy's default.
    def self.[](devset:, metric: nil, **options)
      new(devset, metric, Wire::Departure.taken(Wire::EvaluateOptions, options.compact, "DSPyRb::Evaluate"))
    end

    # DSPy's EvaluationResult for a DSPyRb::Predict, ChainOfThought, ReAct or Module; DSPy applies its overrides.
    def call(program, metric: nil, devset: nil, **overrides)
      evaluation = Execution::Evaluation.new(metric || self.metric, devset: devset || self.devset)

      overrides = Wire::Departure.taken(Wire::EvaluateOverrides, overrides.compact, "DSPyRb::Evaluate#call")

      evaluation.evaluate(program, predictor(program), options, overrides)
    end

    private

    # The description Python builds a predictor from; none for a Module, which Python calls back.
    def predictor(program)
      case program
      when Predict then program.predictor
      when Module then nil
      else
        raise Error,
              "DSPyRb::Evaluate#call scores a DSPyRb::Predict, its kinds or a Module, not #{Error.class_of(program)}"
      end
    end
  end
end
