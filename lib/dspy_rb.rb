# frozen_string_literal: true

require "dry-configurable"
require "dry-initializer"
require "dry-struct"
require "dry-types"
require "json"

require_relative "dspy_rb/version"
require_relative "dspy_rb/wire"
require_relative "dspy_rb/errors"
require_relative "dspy_rb/values/types"
require_relative "dspy_rb/values/spend"
require_relative "dspy_rb/values/prediction"
require_relative "dspy_rb/values/example"
require_relative "dspy_rb/values/evaluation_result"
require_relative "dspy_rb/values/dataset"
require_relative "dspy_rb/values/context"
require_relative "dspy_rb/values/fault"
require_relative "dspy_rb/values/loss"
require_relative "dspy_rb/values/env"
require_relative "dspy_rb/values/check"
require_relative "dspy_rb/values/list"
require_relative "dspy_rb/values/dict"
require_relative "dspy_rb/values/optional"
require_relative "dspy_rb/values/literal"
require_relative "dspy_rb/secrets"
require_relative "dspy_rb/setup/uv"
require_relative "dspy_rb/setup/environment"
require_relative "dspy_rb/runtime/channel/meter"
require_relative "dspy_rb/runtime/channel/watchdog"
require_relative "dspy_rb/runtime/channel/ending"
require_relative "dspy_rb/runtime/channel/exchange"
require_relative "dspy_rb/runtime/channel/traffic"
require_relative "dspy_rb/runtime/channel/settler"
require_relative "dspy_rb/runtime/channel/writer"
require_relative "dspy_rb/runtime/channel/listener"
require_relative "dspy_rb/runtime/channel/callback"
require_relative "dspy_rb/runtime/channel"
require_relative "dspy_rb/runtime/child"
require_relative "dspy_rb/runtime/python"
require_relative "dspy_rb/runtime/attachment"
require_relative "dspy_rb/runtime/startup"
require_relative "dspy_rb/runtime/registry"
require_relative "dspy_rb/types"
require_relative "dspy_rb/signature"
require_relative "dspy_rb/execution/collector"
require_relative "dspy_rb/execution/context"
require_relative "dspy_rb/execution/step"
require_relative "dspy_rb/execution/evaluation"
require_relative "dspy_rb/execution/toolbox"
require_relative "dspy_rb/execution/rows"
require_relative "dspy_rb/lm"
require_relative "dspy_rb/dummy_lm"
require_relative "dspy_rb/predict"
require_relative "dspy_rb/chain_of_thought"
require_relative "dspy_rb/tool"
require_relative "dspy_rb/react"
require_relative "dspy_rb/module"
require_relative "dspy_rb/evaluate"
require_relative "dspy_rb/metric"
require_relative "dspy_rb/dataset"
require_relative "dspy_rb/data_loader"
require_relative "dspy_rb/python_random"

# Python DSPy from Ruby, in a Python process the gem manages.
module DSPyRb
  extend Dry::Configurable

  # Each setting's value as its type takes it, one it refuses raised naming the setting, never quoting the value.
  taking = ->(name, type) { ->(value) { Wire::Departure.taken(type, value, "DSPyRb.config.#{name}") } }

  # The models a setting takes, told by class, since a context below the API knows one by its description alone.
  LMS = Wire::Types.Instance(LM) | Wire::Types.Instance(DummyLM)
  private_constant :LMS

  setting :lm, constructor: taking[:lm, LMS.optional]
  setting :adapter, constructor: taking[:adapter, Wire::Adapter.optional]

  # Read from DSPY_RB_ENVIRONMENT, so `dspy-rb setup` and the app agree.
  setting :environment,
          default: ENV.fetch("DSPY_RB_ENVIRONMENT", "~/.cache/dspy-rb"),
          constructor: ->(path) { File.expand_path(taking[:environment, Wire::Types::Strict::String][path]) }
  setting :threads, default: 8, constructor: taking[:threads, Wire::Types::Strict::Integer.constrained(gteq: 1)]

  # Keys go here: Python reads them once, as it starts, and none travels in a request.
  setting :env, default: Values::Env.of({}), constructor: ->(env) { Values::Env.of(env) }

  # Each kind of number constrained apart, since a constraint on their sum compares whatever is given.
  seconds = Wire::Types::Strict::Integer.constrained(gteq: 0) | Wire::Types::Strict::Float.constrained(gteq: 0)

  setting :grace, default: 30, constructor: taking[:grace, seconds]

  # DSPy's own logs to stderr, on by default as in DSPy; a spawned Python applies it as it starts, a host keeps its own.
  setting :logging, default: true, constructor: taking[:logging, Wire::Types::Strict::Bool]

  # Taken from DSPY_RB_ATTACH as the gem loads, so neither a forked child nor a process started here uses the ends.
  setting :attach,
          default: Runtime::Attachment.claim(ENV),
          constructor: ->(ends) { ends && Runtime::Attachment.of(ends) }

  Adapter = Wire::Adapter
  Call = Wire::Call
  Prediction = Values::Prediction
  Example = Values::Example
  EvaluationResult = Values::EvaluationResult
  Spend = Values::Spend

  class << self
    def context(lm: nil, adapter: nil, on_call: nil, &)
      refuse_context(lm, on_call)

      outer = Execution::Context.current
      fields = {
        **outer.attributes,
        lm: lm || outer.lm,
        adapter: adapter || outer.adapter,
        on_call: on_call ? [*outer.on_call, on_call].freeze : outer.on_call
      }
      inner = Wire::Departure.taken(Values::Context, fields, "DSPyRb.context")

      Execution::Context.within(inner, &)
    end

    # A reused pool thread would otherwise keep the first caller's context.
    def capture(&)
      Execution::Context.capture(&)
    end

    def start
      Runtime::Registry.current
    end

    def shutdown
      Runtime::Registry.shutdown
    end

    private

    # Each refused before the context is built: a listener before it joins the outer ones, so the refusal names it as
    # it was given, and an LM by its class, as config.lm is.
    def refuse_context(lm, on_call)
      raise Error, "DSPyRb.context cannot take on_call as given" if on_call && !on_call.respond_to?(:call)
      raise Error, "DSPyRb.context cannot take lm as given" unless lm.nil? || LMS.valid?(lm)
    end
  end
end
