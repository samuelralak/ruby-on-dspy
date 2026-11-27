# frozen_string_literal: true

require_relative "wire/types"
require_relative "wire/shape"
require_relative "wire/descriptions"
require_relative "wire/requests"
require_relative "wire/facts"
require_relative "wire/replies"
require_relative "wire/fault"

module DSPyRb
  # The wire between Ruby and Python, defined once; `rake wire` writes Python's copy.
  module Wire
    PROTOCOL = 1
    REQUESTS_FD = 3
    REPLIES_FD = 4
    # A host's two ends: the one Ruby reads replies from, then the one it writes requests to.
    ATTACH = "DSPY_RB_ATTACH"

    # A line that is not one of the wire's replies, named by where it departs, and the request it names, if any.
    class Invalid < Error
      attr_reader :id

      # Exception takes its message as it is made.
      def initialize(message, id = nil)
        @id = id
        super(message)
      end
    end

    class << self
      def read(line)
        data = parse(line)
        shape = data.is_a?(::Hash) && REPLY[data[:kind]]

        raise Invalid.new("a line of no reply kind the wire has", ruby_request(data)) unless shape

        built(shape, data)
      end

      def write(request) = JSON.generate(request.to_h)

      private

      def parse(line)
        JSON.parse(line, symbolize_names: true, allow_duplicate_key: false)
      rescue JSON::ParserError
        # The parser's own message quotes the line.
        raise Invalid, "a line that is not JSON with distinct keys"
      end

      def built(shape, data)
        shape.new(data)
      rescue Dry::Struct::Error, Error
        named = ruby_request(data)
        reply = named ? "the reply to request #{named}" : "a reply"

        raise Invalid.new("#{reply} breaks the wire at #{Fault.at(shape, data)}", named)
      end

      # The one rule for which Ruby request a bad line answers: today every line Python writes is a reply to one.
      def ruby_request(data) = (data[:id] if data.is_a?(::Hash) && Types::Id.valid?(data[:id]))
    end
  end
end
