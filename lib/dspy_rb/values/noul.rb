# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's Noul: a yes or no, with how likely yes is (adapters/types/decision.py:36-79).
    class Noul < Decision
      named_in "DSPyRb"

      attribute :value, Wire::Types::Strict::Bool
      attribute? :probability, Wire::Types::Strict::Float

      # DSPy's Noul[(True, "..."), (False, "...")] as Noul[true => "...", false => "..."], true first as DSPy sorts it.
      def self.[](options)
        Declaration.of("Noul", Array(options).sort_by { |value, _| value == true ? 0 : 1 })
      end
    end
  end
end
