# frozen_string_literal: true

module DSPyRb
  module Wire
    # Every message's base: keys strict, and an omittable key left out, never null.
    class Shape < Dry::Struct
      schema schema.strict

      def self.kind_type(name) = Types::Strict::String.default(name).enum(name)

      def self.kind = schema.key(:kind).type.values.first
    end
  end
end
