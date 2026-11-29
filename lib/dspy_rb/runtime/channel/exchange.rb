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

        # What it spent, as Ruby learns it.
        option :meter, default: proc { Meter.new }

        option :queue, default: proc { Thread::Queue.new }, reader: :private
        option :lock, default: proc { Mutex.new }, reader: :private
        option :written, default: proc { false }, reader: :private
        option :cancelled, default: proc { false }, reader: :private
        option :answer, default: proc {}, reader: :private
        option :loss, default: proc {}, reader: :private
        option :serving, default: proc { 0 }, reader: :private
        option :touched, default: proc { now }, reader: :private
        option :kept, default: proc {}, reader: :private

        def id
          request.id
        end

        # Its whole line reached the pipe: a cancel now has a request to stop.
        def written!
          lock.synchronize { @written = true }
        end

        def written?
          lock.synchronize { written }
        end

        # Its caller stopped waiting: none of its callbacks runs from now on.
        def cancel!
          lock.synchronize { @cancelled = true }
        end

        def answered?
          lock.synchronize { !answer.nil? }
        end

        # Answered or cancelled: Ruby waits for nothing of it but its late lines.
        def stopped?
          lock.synchronize { cancelled || !answer.nil? }
        end

        # Its last line, a reply or the Fault a broken one read as.
        def reply
          lock.synchronize { answer }
        end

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
        def keep(error)
          lock.synchronize { @kept = error unless kept }
        end

        # Its last line, giving each model call to `report` as it arrives; a missed window is the block's to answer.
        def wait
          loop do
            item = queue.pop(timeout: remaining)

            return answered(yield) if item.nil? && !alive?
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

        def late?
          late.positive?
        end

        # What it spent as far as Ruby knows, with Python's counts once a reply carries them.
        def spend
          reply = self.reply
          counts = reply.respond_to?(:running) ? [reply.unrecorded, reply.running] : [0, 0]

          meter.spend(*counts)
        end

        # What its caller raises for any end but the reply asked for, with what it spent.
        def error
          kept, ended = lock.synchronize { [self.kept, loss || answer] }
          spend = self.spend

          case kept
          when nil then error_of(ended, spend)
          when Values::Fault then Malformed.new(kept.reason, spend, id)
          # A stop met within one of its callbacks ends it too, with what it spent itself.
          when Stopped then Stopped.new(kept.stop, spend, id)
          else kept
          end
        end

        private

        def error_of(ended, spend)
          request = id

          case ended
          when Values::Loss then Unavailable.new(ended.reason, spend, request)
          when Values::Fault then Malformed.new(ended.reason, spend, request)
          when Wire::Failed then DSPyError.for(ended.error, spend, request)
          when Wire::Stopped then Stopped.new(ended.stop, spend, request)
          when Wire::Cancelled then Cancelled.new(spend, request)
          when Wire::Refused then Refused.new(ended.reason, spend, request)
          else Malformed.new("an unexpected #{ended.kind} reply", spend, request)
          end
        end

        def touch
          lock.synchronize { @touched = now }
        end

        def add(call)
          meter.add(call)
          report&.call(call)
        end

        # Its end, a reply or the loss of its channel, holds its spend still: a late call reaches `report` alone.
        def answered(item)
          lock.synchronize { item.is_a?(Values::Loss) ? @loss = item : @answer = item }

          meter.close
          parent&.meter&.nest(spend)
          item
        end

        def late
          reply = self.reply

          reply.respond_to?(:running) ? reply.running : 0
        end

        def remaining
          lock.synchronize { serving.positive? ? window : [window - (now - touched), 0].max }
        end

        def alive?
          lock.synchronize { serving.positive? || now - touched < window }
        end

        def now
          ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)
        end
      end
    end
  end
end
