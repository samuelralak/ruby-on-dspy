# frozen_string_literal: true

module DSPyRb
  module Values
    # A line of Python's that breaks the wire: why, by where it departs and never by a value, the shape it claims, the
    # Ruby request it belongs to, and a callback's own id to answer it by.
    class Fault < Dry::Struct
      schema schema.strict

      attribute :reason, Wire::Types::Text
      attribute? :shape, Wire::Types::Strict::Class
      attribute? :request, Wire::Types::Id
      attribute? :callback, Wire::Types::Id
    end
  end
end
