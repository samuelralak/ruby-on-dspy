# frozen_string_literal: true

module DSPyRb
  # What keeps keys out of everything the gem prints.
  module Secrets
    # A name that may hold a key: the words Python cuts a message at (python/dspy_rb/server/facts.py), and a token.
    NAME = Regexp.union(
      /authori[sz]ation|bearer|password|secret|cookie|credential/i,
      /(?:api|access|private)[-_ ]?key/i,
      /(?:\A|[-_ ])token\z/i
    )

    # A value that looks like a key, whatever it is named.
    VALUE = /\b(?:sk|key|aiza)[-_][\w\-*.]{4,}/i
    HIDDEN = "[hidden]"

    def self.hidden(value)
      case value
      when ::Hash then value.to_h { |name, item| [name, NAME.match?(name.to_s) ? HIDDEN : hidden(item)] }
      when ::Array then value.map { hidden(_1) }
      when ::String then VALUE.match?(value) ? HIDDEN : value
      else value
      end
    end

    # The variables Python starts with, keys among them, which print as their names only.
    class Env < Dry::Struct
      schema schema.strict

      attribute :variables, Wire::Types::Strict::Hash.map(Wire::Types::Strict::String, Wire::Types::Strict::String)

      def self.of(env) = env.is_a?(Env) ? env : new(variables: env)

      def inspect = "#<#{self.class.name} #{variables.keys.join(" ")}>"
    end
  end
end
