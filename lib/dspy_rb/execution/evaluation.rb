# frozen_string_literal: true

module DSPyRb
  module Execution
    # DSPy's Evaluate, asked from the context in force: DSPy scores each example in Python, calling back a Ruby metric
    # and a Ruby program.
    class Evaluation
      extend Dry::Initializer

      # A Ruby metric: a method, a Proc, or any object that takes `call`.
      param :metric, Wire::Types.Interface(:call).optional, reader: :private
      param :devset, Wire::Types::Strict::Array.of(Wire::Types.Instance(Values::Example)), reader: :private

      # Scores `program`: a predictor Python builds from `predictor`, else a Ruby program it calls back.
      def evaluate(program, predictor, options, overrides)
        raise Error, "no metric: give one to Evaluate[...] or to its call" unless metric

        serve = ->(message) { served(program, message) }
        fields = described(predictor || Wire::RubyProgram.new(ruby: name(program)), options:, overrides:)

        Step.new(predictor && program).ask(Wire::Evaluate, Wire::Evaluated, serve:, **fields) do |reply, spend|
          Values::EvaluationResult.new(score: reply.score, results: results(reply.rows), spend:)
        end
      end

      private

      # The request's description of what DSPy runs: the program, the devset as it crosses, and the metric by its name.
      def described(program, **)
        { program:, devset: devset.map(&:wire), metric: Wire::RubyMetric.new(ruby: name(metric)), ** }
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
        devset.zip(rows).map { |example, row| [example, Values::Prediction[**row.prediction], score(row.score)].freeze }
      end

      def score(score) = score.prediction ? Values::Prediction[**score.prediction] : score.value
    end
  end
end
