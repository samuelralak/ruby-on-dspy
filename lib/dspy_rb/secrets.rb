# frozen_string_literal: true

module DSPyRb
  # What keeps keys out of everything the gem prints.
  module Secrets
    # Where a key or its header may start, in a name or a message; Python's scrub cuts a message at the first.
    WORDS = Regexp.new(
      [
        "(?i)authori[sz]ation",
        "x-(?:goog-)?api-key",
        "(?:api|access|private)[-_ ]?key",
        "bearer",
        "password",
        "secret",
        "cookie",
        "credential"
      ].join("|")
    )

    # A name that may hold a key: one holding a word, or a token.
    NAME = Regexp.union(WORDS, /(?:\A|[-_ ])token\z/i)

    # Text that looks like a key, whatever holds it: a prefixed key, or a long token. Python's scrub reads it too.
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
  end
end
