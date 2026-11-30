# frozen_string_literal: true

module DSPyRb
  # What keeps keys out of everything the gem prints.
  module Secrets
    # Where Python's scrub cuts a message: a word a key follows, never one a provider's sign-in advice needs.
    CUT_AT = /(?i)authori[sz]ation|x-(?:goog-)?api-key|api[-_ ]?key|bearer|secret|password|cookie/

    # A name that may hold a key: CUT_AT's words, a credential, an access or private key, or a token.
    NAME = Regexp.union(CUT_AT, /(?:access|private)[-_ ]?key|credential|(?:\A|[-_ ])token\z/i)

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
