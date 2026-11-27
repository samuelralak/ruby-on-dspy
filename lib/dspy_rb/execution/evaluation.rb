# frozen_string_literal: true

module DSPyRb
  module Execution
    # DSPy's Evaluate and metrics, asked from the context in force: DSPy scores, calling back Ruby's metric and program.
    class Evaluation
      extend Dry::Initializer

      # One of DSPy's own metrics, or a Ruby one: a method, a Proc, or any object that takes `call`.
      param :metric, Wire::Types.Interface(:call).optional, reader: :private

      # The Examples an evaluate scores, which its rows go with in order.
      option :devset, Values::Types::Examples, default: proc { [] }, reader: :private

      # Scores `program`: a predictor Python builds from `predictor`, else a Ruby program it calls back.
      def evaluate(program, predictor, options, overrides)
        raise Error, "no metric: give one to Evaluate[...] or to its call" unless metric

        serve = ->(message) { served(program, message) }
        fields = described(predictor || Wire::RubyProgram.new(ruby: name(program)), options:, overrides:)

        Step.new(predictor && program).ask(Wire::Evaluate, Wire::Evaluated, serve:, **fields) do |reply, spend|
          Values::EvaluationResult.new(score: reply.score, results: results(reply.rows), spend:)
        end
      end

      # One call of one of DSPy's own metrics on an Example and a Prediction, made in Python.
      def measure(example, prediction)
        taken(example, Values::Example)
        taken(prediction, Values::Prediction)
        fields = { metric:, example: example.wire, prediction: prediction.to_h }

        Step.new.ask(Wire::Measure, Wire::Measured, **fields) { |reply, spend| score(reply.score, spend) }
      end

      private

      # Refused by its class alone, never quoting what was given.
      def taken(value, value_class)
        return if value.is_a?(value_class)

        raise Error, "a metric takes a DSPyRb::#{value_class.name.split("::").last}, not a #{value.class}"
      end

      # The request's description of what DSPy runs: the program, the devset as it crosses, and the metric, a Ruby one
      # by its name.
      def described(program, **)
        described = metric.is_a?(Wire::Metric) ? metric : Wire::RubyMetric.new(ruby: name(metric))

        { program:, devset: devset.map(&:wire), metric: described, ** }
      end

      # The name Python gives its counterpart of a Ruby callable: a method's, `<lambda>` for a Proc, else its class's
      # own, which DSPy names a metric's column by (dspy/evaluate/evaluate.py:190).
      def name(callable)
        case callable
        when ::Method then callable.name.to_s
        when ::Proc then "<lambda>"
        else callable.class.name&.split("::")&.last || callable.class.inspect
        end
      end

      # A callback's Ruby code: the program on an example's inputs, or the metric on an example and the program's
      # outputs, Evaluate passing no trace (dspy/evaluate/evaluate.py:174-175).
      def served(program, message)
        returned = case message
                   when Wire::ProgramCall then program.call(**message.inputs)
                   when Wire::MetricCall then scored(message)
                   else raise Error, "an evaluate takes no #{message.kind} callback"
                   end

        returned.is_a?(Values::Prediction) ? { prediction: returned.to_h } : { value: returned }
      end

      def scored(message) = metric.call(Values::Example.of(message.example), Values::Prediction[**message.prediction])

      # Each example given, with the outputs and score of its row, rows coming in devset order.
      def results(rows)
        devset.zip(rows).map { |example, row| [example, Values::Prediction[**row.prediction], score(row.score)] }
      end

      # A Score as Ruby's value, a prediction's outputs as a Prediction with what was spent for it.
      def score(score, spend = Values::Spend.new)
        score.prediction ? Values::Prediction.of(score.prediction, spend) : score.value
      end
    end
  end
end
