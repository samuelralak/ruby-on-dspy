# frozen_string_literal: true

module DSPyRb
  module Runtime
    class Channel
      # One request and every line Python writes for it, its window, and what answers Python's callbacks for it.
      class Exchange
        extend Dry::Initializer

        param :request, Wire::Types.Instance(Wire::Shape)

        # How long Python may write nothing for it, while no callback of its is being served.
        option :window, Wire::Types::Number

        # Takes each of its model calls as it completes.
        option :report, Wire::Types.Interface(:call).optional, default: proc {}, reader: :private

        # Answers a callback of its: takes the Callback and the callback's message, and gives Returned's keys.
        option :serve, Wire::Types.Interface(:call).optional, default: proc {}

        # Holds one of the slots of Python's pool until its reply.
        option :pooled, Wire::Types::Strict::Bool, default: proc { false }

        # The request whose callback it was made within, whose spend takes this one's as it replies.
        option :parent, Wire::Types.Instance(Exchange).optional, default: proc {}, reader: :private

        option :queue, default: proc { Thread::Queue.new }, reader: :private
        option :lock, default: proc { Mutex.new }, reader: :private
        option :recorded, default: proc { [] }, reader: :private
        option :written, default: proc { false }, reader: :private
        option :answer, default: proc {}, reader: :private
        option :serving, default: proc { 0 }, reader: :private
        option :touched, default: proc { now }, reader: :private
        option :missed, default: proc { 0 }, reader: :private
        option :kept, default: proc {}, reader: :private
        option :nested, default: proc { Values::Spend.new }, reader: :private

        def id = request.id

        # Its whole line reached the pipe: a cancel now has a request to stop.
        def written! = lock.synchronize { @written = true }

        def written? = lock.synchronize { written }

        def answered? = lock.synchronize { !answer.nil? }

        # Its last line, a reply or the Fault a broken one read as.
        def reply = lock.synchronize { answer }

        # Python wrote a line for it, so its window starts again.
        def deliver(item)
          touch
          queue.push(item)
        end

        # Its window waits while Ruby serves one of its callbacks, and starts again after.
        def serving_callback
          lock.synchronize { @serving += 1 }

          yield
        ensure
          lock.synchronize { @serving -= 1 }

          touch
        end

        # The first fatal exception one of its callbacks raised, for its caller to raise after the reply.
        def keep(error) = lock.synchronize { @kept = error unless kept }

        # A model call of its that Ruby could not read, counted beside those Python could not record.
        def miss = lock.synchronize { @missed += 1 }

        # What a request made within one of its callbacks spent, counted in its own until its reply.
        def nest(spend) = lock.synchronize { @nested += spend unless recorded.frozen? }

        # Its last line, giving each model call to `report` as it arrives; a missed window is the block's to answer.
        def wait
          loop do
            item = queue.pop(timeout: remaining)

            return yield if item.nil? && !alive?
            next if item.nil?
            next add(item.call) if item.is_a?(Wire::Progress)

            return answered(item)
          end
        end

        # The model calls still running at its reply, each given to `report` as it arrives, within a window apiece.
        def trail
          late.times do
            item = queue.pop(timeout: window)

            break unless item.is_a?(Wire::Progress)

            add(item.call)
          end
        end

        def late? = late.positive?

        # The model calls that arrived before its reply.
        def calls = lock.synchronize { recorded.dup.freeze }

        # Its own calls, then those of the requests made within its callbacks, which also sum into its counts.
        def spend
          reply = self.reply

          return unless reply.respond_to?(:running)

          nested, missed = lock.synchronize { [self.nested, self.missed] }
          own = Values::Spend.new(calls:, unrecorded: reply.unrecorded + missed, running: reply.running)

          (own + nested).new(request: id)
        end

        # What its caller raises for a reply other than the one asked for, with what its request spent.
        def error
          kept = lock.synchronize { self.kept }

          return Malformed.new(kept.reason) if kept.is_a?(Values::Fault)

          kept || error_of(reply)
        end

        private

        def error_of(reply)
          case reply
          when Wire::Failed then DSPyError.for(reply.error, spend)
          when Wire::Stopped then Stopped.new(reply.stop, spend)
          when Wire::Cancelled then Cancelled.new(spend)
          when Wire::Refused then Refused.new(reply.reason)
          else Error.new("an unexpected #{reply.kind} reply")
          end
        end

        def touch = lock.synchronize { @touched = now }

        def add(call)
          lock.synchronize { recorded << call unless recorded.frozen? }

          report&.call(call)
        end

        # Its reply freezes its calls: a late one reaches `report` alone.
        def answered(item)
          return item if item.is_a?(Values::Loss)

          lock.synchronize do
            @answer = item
            recorded.freeze
          end

          spend = self.spend

          parent&.nest(spend) if spend
          item
        end

        def late
          reply = self.reply

          reply.respond_to?(:running) ? reply.running : 0
        end

        def remaining = lock.synchronize { serving.positive? ? window : [window - (now - touched), 0].max }

        def alive? = lock.synchronize { serving.positive? || now - touched < window }

        def now = ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)
      end
    end
  end
end
