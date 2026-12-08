# frozen_string_literal: true

module DSPyRb
  module Wire
    # Every struct's base, a message's and a value's: keys strict, hashed anew, inspected by the name the gem gives it.
    class Structure < Dry::Struct
      schema schema.strict

      # A struct declared in an attribute's block takes this base too.
      abstract

      # Its hash worked out on each call, since Dry::Struct keeps one that Marshal and YAML carry to another process.
      include Dry::Equalizer(:__attributes__, inspect: false)

      # The name the gem gives it at its top or under Types, else its class's own, a subclass's too.
      def self.shown_name
        @shown_name || name || inspect
      end

      # Named in `namespace`, as DSPyRb::Prediction holds DSPyRb::Values::Prediction.
      def self.named_in(namespace)
        @shown_name = "#{namespace}::#{name.split("::").last}"
      end

      private_class_method :named_in

      # Each attribute as held, since a value's [] may read its own fields.
      def inspect
        shown = self.class.attribute_names.map { " #{_1}=#{__attributes__[_1].inspect}" }

        "#<#{self.class.shown_name}#{shown.join}>"
      end
    end
  end
end
