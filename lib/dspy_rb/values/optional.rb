# frozen_string_literal: true

module DSPyRb
  module Values
    # A field type: a type or nothing.
    class Optional < Wire::Structure
      named_in "DSPyRb::Types"

      attribute :of, Wire::Types::Any

      def self.[](of)
        new(of:)
      end
    end
  end
end
