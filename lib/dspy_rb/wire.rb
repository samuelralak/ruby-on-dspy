# frozen_string_literal: true

require_relative "wire/types"
require_relative "wire/json"
require_relative "wire/shape"
require_relative "wire/records"
require_relative "wire/descriptions"
require_relative "wire/requests"
require_relative "wire/facts"
require_relative "wire/replies"
require_relative "wire/in_flight"
require_relative "wire/departure"

module DSPyRb
  # The wire between Ruby and Python, defined once; `rake wire` writes Python's copy.
  module Wire
    PROTOCOL = 3
    REQUESTS_FD = 3
    REPLIES_FD = 4

    # Seconds between Python's alive lines while anything of Ruby's is open in it.
    ALIVE_INTERVAL = 1

    # A host's two ends: the one Ruby reads replies from, then the one it writes requests to.
    ATTACH = "DSPY_RB_ATTACH"

    # Each side writes only its own lines, and reads only the other's.
    FROM_RUBY = [*REQUESTS, Returned, Raised, Cancel].freeze
    FROM_PYTHON = [*REPLIES, Progress, Alive, *CALLBACKS].freeze
    KINDS = FROM_PYTHON.to_h { [_1.kind, _1] }.freeze

    def self.write(message)
      JSON.generate(message.to_h)
    end
  end
end
