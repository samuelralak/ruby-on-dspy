# frozen_string_literal: true

module DSPyRb
  module Runtime
    class Channel
      # Each request's window, how long Python may write nothing for it, from DSPy's defaults in the welcome.
      class Deadline
        extend Dry::Initializer

        HELLO = 120
        DESCRIBE = 60

        # A Hub download writes nothing meanwhile: HotPotQA's fullwiki is 387 MB.
        LOAD = 3_600
        ATTEMPT_SLACK = 60

        # None until the welcome, before which only hello is asked.
        param :welcome, Wire::Types.Instance(Wire::Welcome).optional, default: proc {}, reader: :private

        # A request that makes model calls waits as long as one may take: each call's line starts its window again.
        def for(shape, fields)
          return HELLO if shape == Wire::Hello
          return LOAD if shape == Wire::Load

          # On a host, a pooled request that names no LM runs on the host's own configured one, as DSPy runs it. A
          # call may wait up to the deadline for a permit and then run up to the deadline, writing nothing meanwhile.
          return (2 * welcome.host.deadline) + ATTEMPT_SLACK if welcome.host && Wire::POOLED.include?(shape)

          # Elsewhere a request with no LM makes no model call: a describe, or an evaluate or metric run with none.
          return DESCRIBE unless fields.key?(:lm)
          return generated(fields) if shape == Wire::Generate

          called(fields.fetch(:lm), fields[:adapter])
        end

        private

        # A direct call makes each candidate in turn, each with every attempt its LM may make, and no adapter falls back
        # (dspy/clients/execution.py:497-507); the call's own timeout comes before its LM's.
        def generated(fields)
          lm, given = fields.fetch_values(:lm, :options)
          options = lm.is_a?(Wire::LM) ? lm.options : {}

          candidates(given, options) * tries(options) * (timeout(options.merge(given.slice(:timeout))) + ATTEMPT_SLACK)
        end

        # As many as the call asks for, else its LM (dspy/clients/execution.py:122-124).
        def candidates(given, options)
          asked = [given[:n], given[:num_generations], options[:n], options[:num_generations]]

          asked.find { _1.is_a?(::Integer) && _1.positive? } || 1
        end

        # As long as every attempt DSPy may make with `lm` and `adapter` may take.
        def called(lm, adapter)
          options = lm.is_a?(Wire::LM) ? lm.options : {}

          attempts(options, adapter) * (timeout(options) + ATTEMPT_SLACK)
        end

        def defaults
          welcome.defaults
        end

        # A chat or XML adapter retries once as JSON (dspy/adapters/chat_adapter.py:92).
        def attempts(options, adapter)
          tries(options) * (falls_back?(adapter) ? 2 : 1)
        end

        # The LM's own retries, and its first try.
        def tries(options)
          options.fetch(:num_retries, defaults.num_retries) + 1
        end

        def timeout(options)
          return options[:timeout] if options[:timeout].is_a?(Numeric)

          case options[:engine]
          when "lm15" then defaults.lm15_timeout
          when "litellm" then defaults.litellm_timeout
          # DSPy's auto engine may pick either (dspy/clients/backend_selection.py:45).
          else [defaults.lm15_timeout, defaults.litellm_timeout].max
          end
        end

        def falls_back?(adapter)
          adapter.nil? || (adapter.kind != "json" && adapter.options[:use_json_adapter_fallback] != false)
        end
      end
    end
  end
end
