# frozen_string_literal: true

module DSPyRb
  module Values
    # A field type: a list of one type.
    class List < Wire::Structure
      named_in "DSPyRb::Types"

      attribute :of, Wire::Types::Any

      def self.[](of)
        new(of:)
      end
    end
  end
end
