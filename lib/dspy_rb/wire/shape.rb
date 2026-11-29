# frozen_string_literal: true

module DSPyRb
  module Wire
    # Every message's base: keys strict, and an omittable key left out, never null.
    class Shape < Dry::Struct
      schema schema.strict

      def self.kind_type(name)
        Types::Strict::String.default(name).enum(name)
      end

      def self.kind
        schema.key(:kind).type.values.first
      end

      # Each key-like value hidden, so no key reaches a console, a log or an error tracker. Read by `[]`, since
      # Stop's own `attributes` hides dry-struct's reader of that name.
      def inspect
        shown = self.class.attribute_names.map { " #{_1}=#{Secrets.hidden(self[_1]).inspect}" }

        "#<#{self.class.name}#{shown.join}>"
      end
    end
  end
end
