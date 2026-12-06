# frozen_string_literal: true

module DSPyRb
  module Execution
    # A metric as DSPy calls it: DSPy's own, built from its description, or a Ruby one, called back as DSPy passed.
    class Scorer
      extend Dry::Initializer

      # The parameter kinds Python's stand-in takes, in the order Python takes them; a block's has no counterpart.
      KINDS = Wire::Parameter.schema.key(:kind).type.values

      # DSPy's own metric's description, or a Ruby callable.
      param :metric, Values::Types::Metric, reader: :private

      # What Python builds: DSPy's own metric, else a stand-in taking the Ruby metric's parameters, by Python's name.
      def description
        return metric if metric.is_a?(Wire::Metric)

        Wire::RubyMetric.new(ruby: name, parameters:)
      end

      # The Ruby metric on as many arguments as DSPy passed, GEPA's predictor name and its trace last, None as nil.
      def call(message)
        example = Values::Example.of(message.example)
        outputs = Values::Types.retyped(message.prediction, message.typed)
        prediction = outputs && Values::Prediction[**outputs]
        given = [example, prediction, steps(message.trace), message.pred_name, steps(message.pred_trace)]

        metric.call(*given.first(message.given))
      end

      private

      # Each step of DSPy's trace as [name, inputs, outputs], DSPy's own types among them held again.
      def steps(trace)
        trace&.map do |step|
          held = Values::Types.retyped({ inputs: step.inputs, outputs: step.outputs }, step.typed)

          [step.predictor, held[:inputs], Values::Prediction[**held[:outputs]]]
        end
      end

      # Python's name for its counterpart, which DSPy names a metric's column by (dspy/evaluate/evaluate.py:190).
      def name
        case metric
        when ::Method then metric.name.to_s
        when ::Proc then "<lambda>"
        else metric.class.name&.split("::")&.last || metric.class.inspect
        end
      end

      # Each as Ruby reports it, positional ones in Python's order, since DSPy passes them by place.
      def parameters
        reported.each_with_index.sort_by { |(kind, _), index| [KINDS.index(kind), index] }.map do |(kind, name), _|
          Wire::Parameter.new({ kind:, name: }.compact)
        end
      end

      # Kinds and names, a block's left out; a proc takes any number of arguments, as a rest does.
      def reported
        given = callable.parameters.map { |kind, name| [kind.to_s, name&.to_s] }.select { KINDS.include?(_1.first) }
        loose = metric.is_a?(::Proc) && !metric.lambda? && given.none? { _1.first == "rest" }

        loose ? [*given, ["rest", nil]] : given
      end

      def callable
        metric.is_a?(::Method) || metric.is_a?(::Proc) ? metric : metric.method(:call)
      end
    end
  end
end
