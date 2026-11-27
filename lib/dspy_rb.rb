# frozen_string_literal: true

require "dry-configurable"
require "dry-initializer"
require "dry-struct"
require "dry-types"
require "json"

require_relative "dspy_rb/version"
require_relative "dspy_rb/errors"
require_relative "dspy_rb/errors/dspy"
require_relative "dspy_rb/wire"
require_relative "dspy_rb/lm"
require_relative "dspy_rb/setup/uv"
require_relative "dspy_rb/setup/environment"
require_relative "dspy_rb/runtime/replies"
require_relative "dspy_rb/runtime/channel"
require_relative "dspy_rb/runtime/child"
require_relative "dspy_rb/runtime/deadline"
require_relative "dspy_rb/runtime/python"
require_relative "dspy_rb/runtime/startup"
require_relative "dspy_rb/runtime/registry"
require_relative "dspy_rb/types"
require_relative "dspy_rb/signature"
require_relative "dspy_rb/execution/collector"
require_relative "dspy_rb/execution/context"
require_relative "dspy_rb/prediction"
require_relative "dspy_rb/predict"
require_relative "dspy_rb/chain_of_thought"
require_relative "dspy_rb/module"
require_relative "dspy_rb/setup/cli"

# Python DSPy from Ruby, in a Python process the gem manages.
module DSPyRb
  extend Dry::Configurable

  setting :lm, constructor: (LM | Wire::HostLM).optional
  setting :adapter, constructor: Wire::Adapter.optional
  # Read from DSPY_RB_ENVIRONMENT, so `dspy-rb setup` and the app agree.
  setting :environment,
          default: ENV.fetch("DSPY_RB_ENVIRONMENT", "~/.cache/dspy-rb"),
          constructor: ->(path) { File.expand_path(path) }
  setting :threads, default: 8, constructor: Wire::Types::Strict::Integer.constrained(gteq: 1)
  # Keys go here: Python reads them once, as it starts, and none travels in a request.
  setting :env,
          default: {}.freeze,
          constructor: Wire::Types::Strict::Hash.map(Wire::Types::Strict::String, Wire::Types::Strict::String)
  setting :grace, default: 30, constructor: Wire::Types::Number.constrained(gteq: 0)
  setting :attach, default: ENV.fetch(Wire::ATTACH, nil)

  Adapter = Wire::Adapter
  Call = Wire::Call

  class << self
    def context(lm: nil, adapter: nil, on_call: nil, &)
      outer = Execution::Context.current
      inner = outer.new(
        lm: lm || outer.lm,
        adapter: adapter || outer.adapter,
        on_call: on_call ? [*outer.on_call, on_call].freeze : outer.on_call
      )

      Execution::Context.within(inner, &)
    end

    # A reused pool thread would otherwise keep the first caller's context.
    def capture(&) = Execution::Context.capture(&)

    def start = Runtime::Registry.current

    def shutdown = Runtime::Registry.shutdown
  end
end
