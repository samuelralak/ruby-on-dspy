# frozen_string_literal: true

module Conformance
  # A Ruby value as JSON, as python/tests/support/conformance/seen.py gives a Python one: an Example's and a
  # Prediction's fields in order, a tool by its name, description and DSPy's arguments, and a program as DSPy builds it,
  # which only Python can describe whole.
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
      end
    }.freeze

    # JSON's own values, a name among them, as they are.
    PLAIN = [::String, ::Symbol, ::Numeric, ::TrueClass, ::FalseClass, ::NilClass].freeze

    class << self
      # `describe` gives a program's description, its predictors' signatures whole among it, as DSPy builds it.
      def of(value, describe)
        case value
        when ::Hash then value.transform_values { of(_1, describe) }
        when ::Array then value.map { of(_1, describe) }
        when *PLAIN then value
        when DSPyRb::Predict then describe.call(value)
        else of(form(value), describe)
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
