# frozen_string_literal: true

module DSPyRb
  module Values
    # A record's field as declared: its name and type, its description, and whether it is required or its default.
    class RecordField < Wire::Structure
      named_in "DSPyRb::Types"

      attribute :name, Wire::Types::Strict::String
      attribute :type, Wire::Types::Any
      attribute(:desc, Wire::Types::Strict::String.optional.constructor { Types.frozen(_1) })
      attribute :required, Wire::Types::Strict::Bool

      # Copied and frozen through, so no reader changes what a later record or the wire takes.
      attribute(:default, Wire::Types::Any.constructor { Types.frozen(_1) })
    end
  end
end
