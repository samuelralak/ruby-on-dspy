# frozen_string_literal: true

module DSPyRb
  module Wire
    # Every message's base: an omittable key left out, never null.
    class Shape < Structure
      def self.kind_type(name)
        Types::Strict::String.default(name).enum(name)
      end

      def self.kind
        schema.key(:kind).type.values.first
      end

      # Key-like values hidden: a message may carry an LM's options or a provider's text.
      def inspect
        shown = self.class.attribute_names.map { " #{_1}=#{Secrets.hidden(self[_1]).inspect}" }

        "#<#{self.class.shown_name}#{shown.join}>"
      end
    end
  end
end
