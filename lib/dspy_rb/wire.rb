# frozen_string_literal: true

require_relative "wire/types"
require_relative "wire/shape"
require_relative "wire/descriptions"
require_relative "wire/requests"
require_relative "wire/facts"
require_relative "wire/replies"

module DSPyRb
  # The wire between Ruby and Python, defined once; `rake wire` writes Python's copy.
  module Wire
    PROTOCOL = 1
    REQUESTS_FD = 3
    REPLIES_FD = 4
    # A host's two ends: the one Ruby reads replies from, then the one it writes requests to.
    ATTACH = "DSPY_RB_ATTACH"

    # A line that is not one of the wire's replies.
    class Invalid < Error; end

    class << self
      def read(line)
        data = JSON.parse(line, symbolize_names: true, allow_duplicate_key: false)
        shape = data.is_a?(::Hash) && REPLY[data[:kind]]

        raise Invalid, "a line of no reply kind the wire has" unless shape

        shape.new(data)
      rescue JSON::ParserError, Dry::Struct::Error => e
        raise Invalid, "a line that is not one of the wire's replies: #{e.message}"
      end

      def write(request) = JSON.generate(request.to_h)
    end
  end
end
