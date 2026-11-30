# frozen_string_literal: true

require "English"

module DSPyRb
  module Runtime
    class Channel
      # A model call's gates, on a thread of their own and waited for at most BOUND; a call never sent is reported.
      class Gate
        extend Dry::Initializer

        # Only a guard against a gate that hangs, since a gate answers at once from what the app already holds.
        BOUND = 60

        param :exchange, Wire::Types.Instance(Exchange), reader: :private
        param :pending, Wire::Types.Instance(Wire::PendingCall), reader: :private
        option :channel, Wire::Types.Instance(Channel), reader: :private
        option :lock, default: proc { Mutex.new }, reader: :private
        option :answered, default: proc { false }, reader: :private

        # What the gates raised, of any kind, read as their thread ends: one outside StandardError refuses the call too.
        option :raised, default: proc {}, reader: :private

        # Given a value as the gates' thread ends, so it is waited for without what they raised being raised here.
        option :ended, default: proc { Thread::Queue.new }, reader: :private

        # Set once the bound passes with the gates still running: they report the call themselves when they return.
        option :late, default: proc { false }, reader: :private

        # What the block, run on a thread of its own, answers; whatever it raises, or no answer in time, stops the call.
        def ask(&)
          asking = Thread.new { asked(&) }

          refuse(Error.new("a gate gave no answer within #{BOUND} s; the call was not sent")) unless in_time?
          refuse(raised) if raised

          asking.value.tap { exchange.reporter.admit(pending) if _1.is_a?(Wire::Returned) }
        end

        private

        def asked
          Thread.current.report_on_exception = false
          yield
        ensure
          reported = lock.synchronize do
            @raised = $ERROR_INFO
            @answered = true
            late
          end

          ended << true
          exchange.reporter.unsent(pending) if reported
        end

        # Whether the gates answered within the bound, or just as it passed.
        def in_time?
          return true if ended.pop(timeout: BOUND)

          lock.synchronize { @late = !answered }

          !late
        end

        # Stops the outermost request at once, as a listener's raise does, and reports the call unless still asking.
        def refuse(error)
          channel.stop(exchange.root, error)
          exchange.reporter.unsent(pending) unless late
          raise error
        end
      end
    end
  end
end
