# frozen_string_literal: true

module DSPyRb
  module Runtime
    class Channel
      # One request's spend as Ruby learns it, held still from the request's end.
      class Meter
        extend Dry::Initializer

        option :lock, default: proc { Mutex.new }, reader: :private
        option :calls, default: proc { [] }, reader: :private
        option :missed, default: proc { 0 }, reader: :private
        option :nested, default: proc { [] }, reader: :private

        # A model call that arrived before the end; a later one is only reported.
        def add(call)
          lock.synchronize { calls << call unless calls.frozen? }
        end

        # A model call Ruby could not read, counted beside those Python could not record; a later one is not.
        def miss
          lock.synchronize { @missed += 1 unless calls.frozen? }
        end

        # What a request made within one of the request's callbacks spent, kept until the end; summed only when asked.
        def nest(spend)
          lock.synchronize { nested << spend unless calls.frozen? }
        end

        def close
          lock.synchronize { calls.freeze }
        end

        def spend(unrecorded, running)
          lock.synchronize do
            Values::Spend.new(
              calls: calls + nested.flat_map(&:calls),
              unrecorded: unrecorded + missed + nested.sum(&:unrecorded),
              running: running + nested.sum(&:running)
            )
          end
        end
      end
    end
  end
end
