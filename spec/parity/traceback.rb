# frozen_string_literal: true

module Parity
  # A tool's traceback, as a case compares it: by its frames' functions and its last line, never its paths.
  module Traceback
    # A frame, whether escaped as JSON inside a text or not: its path, line and source are the machine's and the file's
    # (dspy/utils/exceptions.py:297-299).
    FRAME = /  File (\\?)"[^"]*?\1", line \d+, in (\w+)(\\n|\n)(?:    .*?\3)*/

    # Each text in `value` with each frame by its function alone.
    def self.shown(value)
      case value
      when ::String then value.gsub(FRAME) { "  File, in #{::Regexp.last_match(2)}#{::Regexp.last_match(3)}" }
      when ::Array then value.map { shown(_1) }
      when ::Hash then value.transform_values { shown(_1) }
      else value
      end
    end
  end
end
