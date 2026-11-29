# frozen_string_literal: true

module DSPyRb
  module Values
    # The variables Python starts with, keys among them, which print as their names only.
    class Env < Dry::Struct
      schema schema.strict

      attribute :variables, Wire::Types::Strict::Hash.map(Wire::Types::Strict::String, Wire::Types::Strict::String)

      def self.of(env)
        env.is_a?(Env) ? env : new(variables: env)
      end

      def inspect
        "#<#{self.class.name} #{variables.keys.join(" ")}>"
      end
    end
  end
end
