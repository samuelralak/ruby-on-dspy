# frozen_string_literal: true

module DSPyRb
  module Wire
    # Every message's base: keys strict, and an omittable key left out, never null.
    class Shape < Dry::Struct
      schema schema.strict

      # Its hash worked out on each call, since Dry::Struct keeps one that Marshal and YAML carry to another process.
      include Dry::Equalizer(:__attributes__, inspect: false)

      def self.kind_type(name)
        Types::Strict::String.default(name).enum(name)
      end

      def self.kind
        schema.key(:kind).type.values.first
      end

      # Key-like values hidden.
      def inspect
        shown = self.class.attribute_names.map { " #{_1}=#{Secrets.hidden(self[_1]).inspect}" }

        "#<#{self.class.name}#{shown.join}>"
      end
    end
  end
end
