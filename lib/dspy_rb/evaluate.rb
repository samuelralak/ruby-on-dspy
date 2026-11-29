# frozen_string_literal: true

module DSPyRb
  # DSPy's Evaluate: DSPyRb::Evaluate[devset:, metric:, num_threads: 8].call(program), run by DSPy in Python.
  class Evaluate
    extend Dry::Initializer

    param :devset, Values::Types::Examples, reader: :private
    param :metric, Values::Types::Metric, reader: :private

    # As `[]` makes them.
    param :options, proc { |given, evaluate| taken_options(given, evaluate.class) }, reader: :private

    # Each of DSPy's options by its name; nil leaves DSPy's default.
    def self.[](devset:, metric: nil, **options)
      new(devset, metric, Wire::Departure.taken(Wire::EvaluateOptions, options.compact, name))
    end

    # Options given to `new` of `made`, any other refused by the place alone.
    def self.taken_options(given, made)
      Wire::Departure.taken(Wire::Types.Instance(Wire::EvaluateOptions), given, "#{made.name}.new")
    end

    private_class_method :taken_options

    # DSPy's EvaluationResult for a DSPyRb::Predict, ChainOfThought, ReAct or Module; DSPy applies its overrides.
    def call(program, metric: nil, devset: nil, **overrides)
      evaluation = Execution::Evaluation.new(scoring(metric || self.metric), devset: devset || self.devset)

      overrides = Wire::Departure.taken(Wire::EvaluateOverrides, overrides.compact, "#{self.class.name}#call")

      evaluation.evaluate(program, predictor(program), options, overrides)
    end

    private

    # One of DSPy's own metrics as the description Python runs, told by its exact class, since a wrapper or a subclass
    # may answer its description with a call of its own; any other is Ruby's, called back.
    def scoring(metric)
      metric.instance_of?(Metric) ? metric.description : metric
    end

    # The description Python builds a predictor from; none for a Module, which Python calls back.
    def predictor(program)
      case program
      when Predict then program.predictor
      when Module then nil
      else
        raise Error,
              "#{self.class.name}#call scores a DSPyRb::Predict, its kinds or a Module, not #{Error.class_of(program)}"
      end
    end
  end
end
