# frozen_string_literal: true

module DSPyRb
  module Values
    # The variables Python starts with, keys among them, which print as their names only.
    class Env < Dry::Struct
      schema schema.strict

      VARIABLES = Wire::Types::Strict::Hash.map(Wire::Types::Strict::String, Wire::Types::Strict::String)

      attribute :variables, VARIABLES

      # As DSPyRb.config.env takes them; variables it refuses are named by the setting alone, never quoting a key.
      def self.of(env)
        env.is_a?(Env) ? env : new(variables: Wire::Departure.taken(VARIABLES, env, "DSPyRb.config.env"))
      end

      def inspect
        "#<#{self.class.name} #{variables.keys.join(" ")}>"
      end
    end
  end
end
