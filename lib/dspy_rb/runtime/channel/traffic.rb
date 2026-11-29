# frozen_string_literal: true

module DSPyRb
  module Runtime
    class Channel
      # One channel's open exchanges by id, the slots of Python's pool they hold, and the loss that ends them all.
      class Traffic
        extend Dry::Initializer

        # The longest a request waits for a slot of Python's pool, whose calls may run as long as DSPy's do.
        ADMISSION = 3_600

        # At most this many requests that take a pool thread are in Python at once, so none waits there for a thread.
        param :limit, Wire::Types::Strict::Integer.constrained(gteq: 1), reader: :private

        option :lock, default: proc { Mutex.new }, reader: :private
        option :changed, default: proc { ConditionVariable.new }, reader: :private
        option :exchanges, default: proc { {} }, reader: :private
        option :pool, default: proc { Set.new }, reader: :private

        # The first loss wins: every later request is refused with it.
        option :losses, default: proc { [] }, reader: :private

        def limit=(limit)
          lock.synchronize do
            # An attached host's threads are known only once its welcome arrives.
            @limit = limit

            changed.broadcast
          end
        end

        def [](id)
          lock.synchronize { exchanges[id] }
        end

        def lost
          lock.synchronize { losses.first }
        end

        # Registers it, its window starting now, after waiting at most ADMISSION for a slot of Python's pool when it
        # takes one.
        def admit(exchange)
          lock.synchronize do
            room(exchange) if exchange.pooled
            standing(exchange)

            pool << exchange.id if exchange.pooled
            exchanges[exchange.id] = exchange
            exchange.touch
          end
        end

        # Python wrote a line: each open exchange's window starts again.
        def touch
          lock.synchronize { exchanges.each_value(&:touch) }
        end

        # Its reply frees its slot.
        def release(exchange)
          lock.synchronize do
            pool.delete(exchange.id)
            changed.broadcast
          end
        end

        def drop(exchange)
          lock.synchronize do
            exchanges.delete(exchange.id)
            pool.delete(exchange.id)
            changed.broadcast
          end
        end

        def drain(grace)
          ends = now + grace

          lock.synchronize do
            changed.wait(lock, ends - now) until exchanges.empty? || losses.any? || now >= ends
          end
        end

        # The first loss reaches every exchange: whether this one was it.
        def lose(reason)
          lock.synchronize do
            next false if losses.any?

            losses << Values::Loss.new(reason:)

            exchanges.each_value { _1.deliver(losses.first) }

            changed.broadcast
            true
          end
        end

        private

        def room(exchange)
          ends = now + ADMISSION

          changed.wait(lock, ends - now) while full? && now < ends

          return unless full?

          reason = "Python's #{limit} pool threads stayed busy for #{ADMISSION} s"

          raise unavailable(exchange, reason)
        end

        def standing(exchange)
          raise unavailable(exchange, losses.first.reason) if losses.any?
        end

        # Raised before the request is sent, so it spent nothing.
        def unavailable(exchange, reason)
          Unavailable.new(reason, Values::Spend.new, exchange.id)
        end

        # A loss ends the wait for room.
        def full?
          pool.size >= limit && losses.empty?
        end

        def now
          ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)
        end
      end
    end
  end
end
