# frozen_string_literal: true

require "digest"
require "dry-configurable"
require "dry-initializer"
require "dry-struct"
require "dry-types"
require "json"
require "prism"

require_relative "dspy_rb/version"
require_relative "dspy_rb/wire"
require_relative "dspy_rb/errors"
require_relative "dspy_rb/values/reasoning"
require_relative "dspy_rb/values/history"
require_relative "dspy_rb/values/tool_calls"
require_relative "dspy_rb/values/model"
require_relative "dspy_rb/values/media"
require_relative "dspy_rb/values/image"
require_relative "dspy_rb/values/audio"
require_relative "dspy_rb/values/attachment"
require_relative "dspy_rb/values/spend"
require_relative "dspy_rb/values/literal"
require_relative "dspy_rb/values/declaration"
require_relative "dspy_rb/values/decision"
require_relative "dspy_rb/values/noul"
require_relative "dspy_rb/values/score"
require_relative "dspy_rb/values/choice"
require_relative "dspy_rb/values/prediction"
require_relative "dspy_rb/values/markers"
require_relative "dspy_rb/values/types"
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
require_relative "dspy_rb/values/record_field"
require_relative "dspy_rb/values/record"
require_relative "dspy_rb/secrets"
require_relative "dspy_rb/setup/uv"
require_relative "dspy_rb/setup/stale"
require_relative "dspy_rb/setup/environment"
require_relative "dspy_rb/runtime/channel/meter"
require_relative "dspy_rb/runtime/channel/watchdog"
require_relative "dspy_rb/runtime/channel/ending"
require_relative "dspy_rb/runtime/channel/reporter"
require_relative "dspy_rb/runtime/channel/exchange"
require_relative "dspy_rb/runtime/channel/traffic"
require_relative "dspy_rb/runtime/channel/settler"
require_relative "dspy_rb/runtime/channel/writer"
require_relative "dspy_rb/runtime/channel/listener"
require_relative "dspy_rb/runtime/channel/gate"
require_relative "dspy_rb/runtime/channel/refill"
require_relative "dspy_rb/runtime/channel/callback"
require_relative "dspy_rb/runtime/channel"
require_relative "dspy_rb/runtime/child"
require_relative "dspy_rb/runtime/python"
require_relative "dspy_rb/runtime/startup"
require_relative "dspy_rb/runtime/registry"
require_relative "dspy_rb/adapters/image"
require_relative "dspy_rb/adapters/audio"
require_relative "dspy_rb/adapters/file"
require_relative "dspy_rb/signatures/types"
require_relative "dspy_rb/signatures/signature"
require_relative "dspy_rb/execution/collector"
require_relative "dspy_rb/execution/around"
require_relative "dspy_rb/execution/context"
require_relative "dspy_rb/execution/inputs"
require_relative "dspy_rb/execution/step"
require_relative "dspy_rb/execution/scorer"
require_relative "dspy_rb/execution/evaluation"
require_relative "dspy_rb/execution/toolbox"
require_relative "dspy_rb/execution/program"
require_relative "dspy_rb/execution/optimization"
require_relative "dspy_rb/execution/rows"
require_relative "dspy_rb/clients/lm"
require_relative "dspy_rb/clients/dummy_lm"
require_relative "dspy_rb/clients/inspect_history"
require_relative "dspy_rb/primitives/base_module"
require_relative "dspy_rb/predict/predict"
require_relative "dspy_rb/predict/chain_of_thought"
require_relative "dspy_rb/adapters/tool"
require_relative "dspy_rb/predict/react"
require_relative "dspy_rb/streaming"
require_relative "dspy_rb/primitives/module"
require_relative "dspy_rb/primitives/parts"
require_relative "dspy_rb/source"
require_relative "dspy_rb/evaluate/evaluate"
require_relative "dspy_rb/teleprompt/optimizer"
require_relative "dspy_rb/teleprompt/labeled_few_shot"
require_relative "dspy_rb/teleprompt/bootstrap_few_shot"
require_relative "dspy_rb/teleprompt/gepa"
require_relative "dspy_rb/teleprompt/mipro_v2"
require_relative "dspy_rb/teleprompt/bootstrap_few_shot_with_optuna"
require_relative "dspy_rb/teleprompt/bootstrap_few_shot_with_random_search"
require_relative "dspy_rb/teleprompt/simba"
require_relative "dspy_rb/teleprompt/re_anchor"
require_relative "dspy_rb/evaluate/metric"
require_relative "dspy_rb/datasets/dataset"
require_relative "dspy_rb/datasets/data_loader"
require_relative "dspy_rb/datasets/python_random"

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

  # Read from RUBY_ON_DSPY_ENVIRONMENT, so `ruby-on-dspy setup` and the app agree; set but empty counts as unset.
  setting :environment,
          default: ENV["RUBY_ON_DSPY_ENVIRONMENT"].then { _1.nil? || _1.empty? ? "~/.cache/ruby-on-dspy" : _1 },
          constructor: taking[:environment, Wire::Types::Path]
  setting :threads, default: 8, constructor: taking[:threads, Wire::Types::Strict::Integer.constrained(gteq: 1)]

  # Keys go here: Python reads them once, as it starts, and none travels in a request.
  setting :env, default: Values::Env.of({}), constructor: ->(env) { Values::Env.of(env) }

  # Each kind of number constrained apart, since a constraint on their sum compares whatever is given.
  seconds = Wire::Types::Strict::Integer.constrained(gteq: 0) | Wire::Types::Strict::Float.constrained(gteq: 0)

  setting :grace, default: 30, constructor: taking[:grace, seconds]

  # DSPy's own logs to stderr, on by default as in DSPy; Python applies it as it starts.
  setting :logging, default: true, constructor: taking[:logging, Wire::Types::Strict::Bool]

  # dspy.configure_cache's keywords, all but restrict_pickle and safe_types, which control the Python types unpickled.
  cache = Wire::Types::Strict::Hash.schema(
    enable_disk_cache?: Wire::Types::Strict::Bool,
    enable_memory_cache?: Wire::Types::Strict::Bool,
    disk_cache_dir?: Wire::Types::Path,
    disk_size_limit_bytes?: Wire::Types::Count,
    memory_max_entries?: Wire::Types::Strict::Integer.constrained(gteq: 1)
  ).strict

  cached = taking[:cache, cache]

  # Applied as Python starts by DSPy's configure_cache; frozen, so nothing skips the check; JSON, as its flag is.
  setting :cache,
          default: {},
          mutable: false,
          constructor: ->(given) { Ractor.make_shareable(Wire::Json.values(cached.call(given), "DSPyRb.config.cache")) }

  # The gate every model call asks where no context sets one, such as one that refuses: none by default.
  setting :before_call, constructor: taking[:before_call, Wire::Types.Interface(:call).optional]

  Adapter = Wire::Adapter
  PendingCall = Wire::PendingCall
  Call = Wire::Call
  StreamResponse = Wire::StreamResponse
  StatusMessage = Wire::StatusMessage
  Prediction = Values::Prediction
  Noul = Values::Noul
  Score = Values::Score
  Choice = Values::Choice
  Example = Values::Example
  History = Values::History
  EvaluationResult = Values::EvaluationResult
  Spend = Values::Spend

  class << self
    def context(lm: nil, adapter: nil, on_call: nil, before_call: nil, around: nil, &)
      hooks = { on_call:, before_call:, around: }

      refuse_context(lm, hooks)

      outer = Execution::Context.current

      # Each hook after those of the contexts around it, which come first.
      stacked = hooks.to_h { |name, hook| [name, hook ? [*outer[name], hook].freeze : outer[name]] }
      fields = { **outer.attributes, lm: lm || outer.lm, adapter: adapter || outer.adapter, **stacked }
      inner = Wire::Departure.taken(Values::Context, fields, "DSPyRb.context")

      Execution::Context.within(inner, &)
    end

    # The LM calls made here go to, as dspy.settings.lm: the context's, else config.lm, else DSPy's in a callback.
    def lm
      Execution::Step.new.own_lm || in_force(Execution::Context.current)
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

    # DSPy's LM in force where it called back, its changes since as a copy; a DummyLM the one holding its answers.
    def in_force(context)
      given = context.in_force

      # A change no copy can make leaves it unknown rather than wrong.
      return if given.nil? || given.changes.keys.intersect?(Wire::LM::KEPT)

      lm = built(given.lm, context)

      given.changes.empty? || lm.nil? ? lm : lm.copy(**given.changes)
    end

    # A new LM from its description; a DummyLM the one an asker holds, which holds its answers.
    def built(described, context)
      return LM.new(described) if described.is_a?(Wire::LM)

      [*context.held, config.lm].grep(DummyLM).find { _1.description == described }
    end

    # Refused before the context is built, so a refusal names what was given, an LM by its class as config.lm does.
    def refuse_context(lm, hooks)
      hooks.each do |name, hook|
        raise Error, "DSPyRb.context cannot take #{name} as given" if hook && !hook.respond_to?(:call)
      end

      raise Error, "DSPyRb.context cannot take lm as given" unless lm.nil? || LMS.valid?(lm)
    end
  end
end
