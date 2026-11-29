# frozen_string_literal: true

module Conformance
  # A Ruby value as JSON, as python/conformance/reference.py gives a Python one: an Example's and a Prediction's fields
  # in order, a tool by its name, description and DSPy's arguments, a ReAct by its predictor's raw text.
  module Seen
    # Each kind of the gem's values the cases show, by the form both sides give it.
    FORMS = {
      DSPyRb::EvaluationResult => lambda do |result|
        { "Prediction" => [["score", result.score], ["results", result.results]] }
      end,
      DSPyRb::Prediction => ->(prediction) { { "Prediction" => prediction.to_h.to_a } },
      DSPyRb::Example => ->(example) { { "Example" => example.items, "input_keys" => example.input_keys&.sort } },
      DSPyRb::Tool => lambda do |tool|
        { "Tool" => { "name" => tool.class.tool_name, "desc" => tool.class.desc, "args" => tool.args } }
      end,
      DSPyRb::ReAct => ->(program) { { "Program" => { "react" => program.instruction } } }
    }.freeze

    # JSON's own values, a name among them, as they are.
    PLAIN = [::String, ::Symbol, ::Numeric, ::TrueClass, ::FalseClass, ::NilClass].freeze

    class << self
      def of(value)
        case value
        when ::Hash then value.transform_values { of(_1) }
        when ::Array then value.map { of(_1) }
        when *PLAIN then value
        else of(form(value))
        end
      end

      private

      def form(value)
        made = FORMS.find { |kind, _| value.is_a?(kind) }&.last

        made ? made.call(value) : raise("no JSON form for #{value.class}")
      end
    end
  end
end
