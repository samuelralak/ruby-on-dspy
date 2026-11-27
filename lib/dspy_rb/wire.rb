# frozen_string_literal: true

require_relative "wire/types"
require_relative "wire/shape"
require_relative "wire/descriptions"
require_relative "wire/requests"
require_relative "wire/facts"
require_relative "wire/replies"
require_relative "wire/callbacks"
require_relative "wire/departure"

module DSPyRb
  # The wire between Ruby and Python, defined once; `rake wire` writes Python's copy.
  module Wire
    PROTOCOL = 2
    REQUESTS_FD = 3
    REPLIES_FD = 4

    # A host's two ends: the one Ruby reads replies from, then the one it writes requests to.
    ATTACH = "DSPY_RB_ATTACH"

    # Each side writes only its own lines, and reads only the other's.
    FROM_RUBY = [*REQUESTS, Returned, Raised, Cancel].freeze
    FROM_PYTHON = [*REPLIES, Progress, *CALLBACKS].freeze
    KINDS = FROM_PYTHON.to_h { [_1.kind, _1] }.freeze

    class << self
      # A message of Python's, or the Values::Fault a line that breaks the wire reads as.
      def read(line)
        data = JSON.parse(line, symbolize_names: true, allow_duplicate_key: false)
        shape = data.is_a?(::Hash) && KINDS[data[:kind]]

        shape ? built(shape, data) : Values::Fault.new(reason: "a line of no kind Python writes")
      rescue JSON::ParserError
        # The parser's own message quotes the line.
        Values::Fault.new(reason: "a line that is not JSON with distinct keys")
      end

      def write(message) = JSON.generate(message.to_h)

      private

      def built(shape, data)
        shape.new(data)
      rescue Dry::Struct::Error, Error
        callback = CALLBACKS.include?(shape)
        request = id(data, callback ? :request : :id)
        reason = "#{named(shape, request)} breaks the wire at #{Departure.at(shape, data)}"

        Values::Fault.new({ reason:, shape:, request:, callback: callback ? id(data, :id) : nil }.compact)
      end

      def named(shape, request)
        return "a #{shape.kind} line" unless request
        return "a callback for request #{request}" if CALLBACKS.include?(shape)
        return "a model call of request #{request}" if shape == Progress

        "the reply to request #{request}"
      end

      # A callback's own id is Python's, so it names the Ruby request it serves in `request`.
      def id(data, key) = Types::Id.valid?(data[key]) ? data[key] : nil
    end
  end
end
