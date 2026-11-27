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

    # Text that looks like a key, whatever holds it: a prefixed key, or a long token. Python's scrub reads this same
    # rule from the wire's definition.
    KEY_LIKE = /(?i)\b(?:sk|key|aiza)[-_][A-Za-z0-9_\-*.]{4,}|[A-Za-z0-9_-]{24,}/
    HIDDEN = "[hidden]"

    def self.hidden(value)
      case value
      when ::Hash then value.to_h { |name, item| [name, NAME.match?(name.to_s) ? HIDDEN : hidden(item)] }
      when ::Array then value.map { hidden(_1) }
      when ::String then value.gsub(KEY_LIKE, HIDDEN)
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
