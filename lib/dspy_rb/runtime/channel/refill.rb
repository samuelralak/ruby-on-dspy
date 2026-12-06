# frozen_string_literal: true

module DSPyRb
  module Runtime
    class Channel
      # A callback's calls' inputs, held as DSPy's trace holds them (dspy/predict/predict.py:251), and what changed.
      class Refill
        extend Dry::Initializer

        # Each call made within it: its request, its inputs as the caller holds them, and as Python holds them.
        option :calls, default: proc { [] }, reader: :protected
        option :lock, default: proc { Mutex.new }, reader: :protected

        # Keeps a call's inputs, so its callback's answer sends back what its code changes in them after.
        def gave(request, inputs, sent)
          lock.synchronize { calls << [request, inputs, sent] }
        end

        # A nested callback's calls, compared from here as Python holds them once its answer has refilled them.
        def adopt(nested)
          nested.lock.synchronize { nested.calls.dup }.each do |request, inputs, sent|
            gave(request, inputs, inputs.to_h { |name, item| [name, copied(item, sent[name])] })
          end
        end

        # Each Array and Hash its calls were given and changed after, as it ended, once with every holder.
        def changed
          holders.filter_map do |item, inputs|
            # Marked text is left as sent, as a call refuses it (execution/inputs.rb:30); so is what can't be sent.
            next if Values::Markers.marked?(item)

            typed = Values::Types.typed(value: item)

            Wire::Ended.new({ inputs:, value: Values::Types.carried(item), typed: }.compact)
          rescue StandardError, ScriptError, SystemStackError
            nil
          end
        end

        private

        # An input as Python holds it once refilled; as sent where it can't be copied, so it spoils no other.
        def copied(item, sent)
          Values::Types.carried(item)
        rescue StandardError, ScriptError, SystemStackError
          sent
        end

        # Each Array and Hash changed since its call, with the inputs holding it; eql?, as Python tells 2.0 from 2.
        def holders
          lock.synchronize { calls.dup }.each_with_object({}.compare_by_identity) do |(request, inputs, sent), found|
            inputs.each do |name, item|
              next unless (item in ::Array | ::Hash) && !Values::Types.carried(item).eql?(sent[name])

              (found[item] ||= []) << { request:, name: name.to_s }
            rescue StandardError, ScriptError, SystemStackError
              nil
            end
          end
        end
      end
    end
  end
end
