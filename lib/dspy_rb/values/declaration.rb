# frozen_string_literal: true

module DSPyRb
  module Values
    # A field type: DSPy's Noul[...], Score[...] or Choice[...] as declared, which DSPy makes from its options as data.
    class Declaration < Dry::Struct
      schema schema.strict

      # Its hash worked out on each call, since Dry::Struct keeps one that Marshal and YAML carry to another process.
      include Dry::Equalizer(:__attributes__, inspect: false)

      attribute :kind, Wire::Types::Strict::String.enum("Noul", "Score", "Choice")
      attribute :options, Wire::Types::Strict::Array

      # Frozen, its options as JSON carries them, refused naming the kind alone; DSPy checks the rest at the first call.
      def self.of(kind, options)
        new(kind:, options: Types.frozen(Wire::Json.value(options, "DSPyRb::Types::#{kind}'s options"))).freeze
      end

      # Membership, as a dry-types type answers it: any Noul, a Score within its levels, a Choice of a declared value.
      def ===(other)
        case kind
        when "Noul" then other.is_a?(Noul)
        when "Score" then other.is_a?(Score) && other.value.between?(0, options.size - 1)
        else other.is_a?(Choice) && options.any? { |value, _| value.eql?(other.value) }
        end
      end

      # As declared, such as DSPyRb::Types::Noul[true => "Blocked", false => "Usable"]; a Score's levels stand alone.
      def inspect
        shown = if kind == "Score" then options.map(&:inspect)
                elsif options.all? { _1 in [_, _] } then options.map { _1.map(&:inspect).join(" => ") }
                else [options.inspect]
                end

        "DSPyRb::Types::#{kind}[#{shown.join(", ")}]"
      end
    end
  end
end
