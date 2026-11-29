# frozen_string_literal: true

module DSPyRb
  module Runtime
    class Channel
      # One request's window: each line of Python's starts it again, and it waits while Ruby serves a callback.
      class Watchdog
        extend Dry::Initializer

        # How long Python may write nothing for the request.
        param :window, Wire::Types::Number, reader: :private

        option :lock, default: proc { Mutex.new }, reader: :private
        option :serving, default: proc { 0 }, reader: :private
        option :touched, default: proc { now }, reader: :private

        def touch
          lock.synchronize { @touched = now }
        end

        # The window waits while the block serves a callback, and starts again after.
        def hold
          lock.synchronize { @serving += 1 }

          yield
        ensure
          lock.synchronize { @serving -= 1 }

          touch
        end

        def remaining
          lock.synchronize { serving.positive? ? window : [window - (now - touched), 0].max }
        end

        def alive?
          lock.synchronize { serving.positive? || now - touched < window }
        end

        private

        def now
          ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)
        end
      end
    end
  end
end
