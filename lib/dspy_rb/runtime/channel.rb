# frozen_string_literal: true

module DSPyRb
  module Runtime
    # Many threads' requests over one Python's two pipes, each reply matched by id.
    class Channel
      extend Dry::Initializer

      option :reader, Wire::Types.Instance(IO), reader: :private
      option :writer, Wire::Types.Instance(IO), reader: :private

      # At most this many calls are in Python at once, so none waits there while its deadline runs.
      option :limit, Wire::Types::Strict::Integer.constrained(gteq: 1), reader: :private

      option :on_loss, Wire::Types.Interface(:call).optional, default: proc {}, reader: :private
      option :lock, default: proc { Mutex.new }, reader: :private
      option :changed, default: proc { ConditionVariable.new }, reader: :private
      option :writing, default: proc { Mutex.new }, reader: :private
      option :waiting, default: proc { {} }, reader: :private
      option :last_id, default: proc { 0 }, reader: :private

      # The first loss wins: every later request is refused with it.
      option :losses, default: proc { [] }, reader: :private

      # Declared last, so everything it reads exists when it starts.
      option :listener,
             default: proc { Thread.new { Replies.new(reader, deliver: method(:deliver), lose: method(:lose)).read } },
             reader: :private

      def limit=(limit)
        lock.synchronize do
          # An attached host's threads are known only once its welcome arrives on this channel.
          @limit = limit
          changed.broadcast
        end
      end

      def lost? = lock.synchronize { !lost.nil? }

      # A missed deadline loses the channel: the call may still be running in Python.
      def ask(shape, deadline:, **fields)
        request = shape.new(id: next_id, **fields)

        waiter = admit(request)

        write(request)
        reply = waiter.pop(timeout: deadline) || lose("no reply within #{deadline} s")

        # Each waiting thread raises a loss of its own, so its backtrace is its own.
        raise Unavailable, reply.message if reply.is_a?(Unavailable)
        raise reply if reply.is_a?(Wire::Invalid)

        reply
      ensure
        release(request) if waiter
      end

      def drain(grace)
        ends = now + grace

        lock.synchronize do
          changed.wait(lock, ends - now) until waiting.empty? || lost || now >= ends
        end
      end

      # Python reads the end of its input, and each call still in flight fails at once.
      def close
        declare("the channel is closed")

        writing.synchronize { writer.close unless writer.closed? }
      end

      # A forked child's copy closes without a lock or a write, since a parent's thread may hold either.
      def forget = [reader, writer].each { _1.close unless _1.closed? }

      private

      # A plain counter under the lock: an Enumerator cannot be advanced from more than one thread.
      def next_id = lock.synchronize { @last_id += 1 }

      def admit(request)
        call = request.is_a?(Wire::CallRequest)

        lock.synchronize do
          changed.wait(lock) while call && full?
          raise Unavailable, lost.message if lost

          Thread::Queue.new.tap { waiting[request.id] = [_1, call] }
        end
      end

      def calls_in_flight = waiting.count { |_, (_, call)| call }

      # A loss ends the wait for room.
      def full? = calls_in_flight >= limit && !lost

      def release(request)
        lock.synchronize do
          waiting.delete(request.id)
          changed.broadcast
        end
      end

      def write(request)
        line = Wire.write(request)

        # A Timeout or other Thread#raise mid-write would leave half a line, which Python cannot tell from a whole one.
        Thread.handle_interrupt(Object => :never) do
          writing.synchronize do
            writer.write(line, "\n")
            writer.flush
          end
        end
      rescue IOError, SystemCallError => e
        raise lose("the request pipe is closed (#{e.class})")
      end

      def deliver(id, reply) = lock.synchronize { waiting[id]&.first&.push(reply) }

      def lose(reason)
        on_loss&.call(self) if declare(reason)

        lock.synchronize { lost }
      end

      # The first loss wakes every caller waiting; a later one changes nothing.
      def declare(reason)
        lock.synchronize do
          next false if lost

          losses << Unavailable.new(reason)

          waiting.each_value { |queue, _| queue.push(lost) }

          changed.broadcast
          true
        end
      end

      # Read only under the lock.
      def lost = losses.first

      def now = ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)
    end
  end
end
