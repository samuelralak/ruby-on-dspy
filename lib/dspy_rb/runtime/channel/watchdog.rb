# frozen_string_literal: true

module DSPyRb
  module Runtime
    class Channel
      # One request's window: each line of Python's starts it again.
      class Watchdog
        extend Dry::Initializer

        # How long Python may write nothing while the request is open.
        param :window, Wire::Types::Number, reader: :private

        option :lock, default: proc { Mutex.new }, reader: :private
        option :touched, default: proc { now }, reader: :private

        def touch
          lock.synchronize { @touched = now }
        end

        def remaining
          lock.synchronize { [window - (now - touched), 0].max }
        end

        def alive?
          lock.synchronize { now - touched < window }
        end

        private

        def now
          ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)
        end
      end
    end
  end
end
