# frozen_string_literal: true

module DSPyRb
  module Execution
    # DSPy's Evaluate and metrics, asked from the context in force: DSPy scores, calling back Ruby's metric and program.
    class Evaluation
      extend Dry::Initializer

      param :metric, Values::Types::Metric, reader: :private

      # The Examples an evaluate scores, which its results go with in order.
      option :devset, Values::Types::Examples, default: proc { [] }, reader: :private

      # Scores `program`: a predictor Python builds from `predictor`, else a Ruby program it calls back.
      def evaluate(program, predictor, options, overrides)
        raise Error, "no metric: give one to Evaluate[...] or to its call" unless metric

        serve = ->(message) { served(program, message) }
        scored = predictor || Wire::RubyProgram.new(ruby: name(program))
        fields = { program: scored, devset: sent_devset(predictor), metric: sent_metric, options:, overrides: }

        Step.new(predictor && program).ask(Wire::Evaluate, Wire::Evaluated, serve:, **fields) do |reply, spend|
          Values::EvaluationResult.new(score: reply.score, results: results(reply.results), spend:)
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

        raise Error, "a metric takes a DSPyRb::#{value_class.name.split("::").last}, not #{Error.class_of(value)}"
      end

      # Each example as sent; DSPy's Evaluate calls a predictor on its inputs (dspy/evaluate/evaluate.py:174).
      def sent_devset(predictor)
        devset.each_with_index.map do |example, index|
          inputs = example.input_keys ? example.inputs.to_h : {}

          Values::Types.refuse_reserved(inputs, "an evaluate's example #{index}", predictor.kind) if predictor
          example.wire
        end
      end

      def sent_metric
        metric.is_a?(Wire::Metric) ? metric : Wire::RubyMetric.new(ruby: name(metric))
      end

      # Python's name for a Ruby callable, which DSPy names a metric's column by (dspy/evaluate/evaluate.py:190).
      def name(callable)
        case callable
        when ::Method then callable.name.to_s
        when ::Proc then "<lambda>"
        else callable.class.name&.split("::")&.last || callable.class.inspect
        end
      end

      # The program on an example's inputs, or the metric with no trace, as Evaluate calls them (evaluate.py:174-175).
      def served(program, message)
        # Only a ReAct's tools are called back for the evaluate's own request.
        return Toolbox.new(program.tools).call(message) if message.is_a?(Wire::ToolCall)

        case message
        when Wire::ProgramCall then program.call(**message.inputs)
        when Wire::MetricCall then scored(message)
        else raise Error, "an evaluate takes no #{message.kind} callback"
        end
      end

      def scored(message)
        metric.call(Values::Example.of(message.example), Values::Prediction[**message.prediction])
      end

      # Each example given, with the outputs and score of its result, results coming in devset order.
      def results(given)
        devset.zip(given).map { |example, each| [example, Values::Prediction[**each.prediction], score(each.score)] }
      end

      # A Score as Ruby's value, a prediction's outputs as a Prediction with what was spent for it.
      def score(wire, spend = Values::Spend.new)
        wire.prediction ? Values::Prediction.of(wire.prediction, spend) : wire.value
      end
    end
  end
end
