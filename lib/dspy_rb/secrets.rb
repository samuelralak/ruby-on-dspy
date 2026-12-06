# frozen_string_literal: true

module DSPyRb
  # What keeps keys out of everything the gem prints.
  module Secrets
    # Where Python's scrub cuts a message: a word a key follows, never one a provider's sign-in advice needs.
    CUT_AT = /(?i)authori[sz]ation|x-(?:goog-)?api-key|api[-_ ]?key|bearer|secret|password|cookie/

    # Words besides CUT_AT's that name a key: a credential, an access or private key.
    HELD = /(?i)(?:access|private)[-_ ]?key|credentials?/

    # A name that may hold a key: CUT_AT's words, HELD's, or a token.
    NAME = Regexp.union(CUT_AT, HELD, /(?:\A|[-_ ])token\z/i)

    # Text that looks like a key, whatever holds it: a prefixed key, or a long token. Python's scrub reads it too.
    KEY_LIKE = /(?i)\b(?:sk|key|aiza)[-_][A-Za-z0-9_\-*.]{4,}|[A-Za-z0-9_-]{24,}/
    HIDDEN = "[hidden]"

    # A key by its prefix: sk- or key- with a digit, so key-value stays; a lower-case one no word has; a JWT at a run.
    PREFIXED = /
      (?i)\b(?:
        (?:(?:sk|key)[-_]|aiza)(?=[A-Za-z0-9_\-*.]*\d)[A-Za-z0-9_\-*.]{4,}
        |(?-i:(?:gh[pousr]_|hf_|gsk_|xai-|pplx-|r8_|rk_(?:live|test)_)[A-Za-z0-9]{20,})
        |(?-i:(?:github_pat_|glpat-|xox[abposr]-)[A-Za-z0-9_-]{20,})
        |(?<!-)(?-i:eyJ)[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*
      )
    /x

    # The value after a key's name in a message, `access_token=...` or `Authorization: Basic ...`; quoted, to its quote.
    NAMED = /
      (?:#{CUT_AT}|#{HELD}|(?i:token))(?:[-_][A-Za-z]+)*\\?["']?\s*[:=]>?\s*\\?["']?
      (?:(?i:bearer|basic|token|digest)\s+)?\K(?:(?<=")[^"\\\n]+|(?<=')[^'\\\n]+|[^\s,;"'}\]\\]+)
    /x

    # A URL's password, as in `postgres://app:...@db`.
    USERINFO = %r{(?<=://)[^\s/:@]*:\K[^\s/@]+(?=@)}

    def self.hidden(value)
      case value
      when ::Hash then value.to_h { |name, item| [name, NAME.match?(name.to_s) ? HIDDEN : hidden(item)] }
      when ::Array then value.map { hidden(_1) }
      when ::String then value.gsub(KEY_LIKE, HIDDEN)
      else value
      end
    end

    # A message with only its clear keys hidden: prefixed, after a key's name, or a URL's password; a UUID stays.
    def self.redacted(text)
      text.gsub(NAMED, HIDDEN).gsub(USERINFO, HIDDEN).gsub(PREFIXED, HIDDEN)
    end
  end
end
