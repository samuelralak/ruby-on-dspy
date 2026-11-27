# frozen_string_literal: true

module DSPyRb
  module Runtime
    # The requests in flight on one channel, the slots of Python's pool they hold, and the loss that ends them all.
    class Flights
      extend Dry::Initializer

      # Why a channel was lost: every request after it is refused with this.
      class Loss < Dry::Struct
        schema schema.strict

        attribute :reason, Wire::Types::Text
      end

      # At most this many requests that take a pool thread are in Python at once, so none waits there in its window.
      param :limit, Wire::Types::Strict::Integer.constrained(gteq: 1), reader: :private

      option :lock, default: proc { Mutex.new }, reader: :private
      option :changed, default: proc { ConditionVariable.new }, reader: :private
      option :open, default: proc { {} }, reader: :private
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

      def [](id) = lock.synchronize { open[id] }

      def lost = lock.synchronize { losses.first }

      # Registers it, after waiting at most one window for a slot of Python's pool when it takes one.
      def admit(flight)
        lock.synchronize do
          room(flight) if flight.pooled
          standing

          pool << flight.id if flight.pooled
          open[flight.id] = flight
        end
      end

      # Its reply frees its slot.
      def release(flight)
        lock.synchronize do
          pool.delete(flight.id)
          changed.broadcast
        end
      end

      def drop(flight)
        lock.synchronize do
          open.delete(flight.id)
          pool.delete(flight.id)
          changed.broadcast
        end
      end

      def drain(grace)
        ends = now + grace

        lock.synchronize do
          changed.wait(lock, ends - now) until open.empty? || losses.any? || now >= ends
        end
      end

      # The first loss reaches every flight: whether this one was it.
      def lose(reason)
        lock.synchronize do
          next false if losses.any?

          losses << Loss.new(reason:)

          open.each_value { _1.deliver(losses.first) }

          changed.broadcast
          true
        end
      end

      private

      def room(flight)
        ends = now + flight.window

        changed.wait(lock, ends - now) while full? && now < ends

        return unless full?

        raise Unavailable, "Python's #{limit} pool threads stayed busy for a whole window (#{flight.window} s)"
      end

      def standing
        raise Unavailable, losses.first.reason if losses.any?
      end

      # A loss ends the wait for room.
      def full? = pool.size >= limit && losses.empty?

      def now = ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)
    end
  end
end
