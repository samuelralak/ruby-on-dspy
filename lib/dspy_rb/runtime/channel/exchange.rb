# frozen_string_literal: true

require "forwardable"

module DSPyRb
  module Runtime
    class Channel
      # One request and every line Python writes for it, its window, and what answers Python's callbacks for it.
      class Exchange
        extend Dry::Initializer
        extend Forwardable

        param :request, Wire::Types.Instance(Wire::Shape)

        # How long Python may write nothing while it is open.
        option :window, Wire::Types::Number

        # Takes each of its model calls as it completes, and the request its outermost caller waits on.
        option :report, Wire::Types.Interface(:call).optional, default: proc {}, reader: :private

        # Answers a callback of its: takes the Callback and the callback's message, and gives Returned's keys.
        option :serve, Wire::Types.Interface(:call).optional, default: proc {}

        # Holds one of the slots of Python's pool until its reply.
        option :pooled, Wire::Types::Strict::Bool, default: proc { false }

        # The request whose callback it was made within, whose spend takes this one's as it replies.
        option :parent, Wire::Types.Instance(Exchange).optional, default: proc {}, reader: :private

        # What it spent, as Ruby learns it.
        option :meter, default: proc { Meter.new }

        # Gives its model calls to `report`, and those its gates let go that never went.
        option :reporter, default: proc { Reporter.new(report, root) }

        option :watchdog, default: proc { Watchdog.new(window) }, reader: :private
        option :queue, default: proc { Thread::Queue.new }, reader: :private
        option :lock, default: proc { Mutex.new }, reader: :private
        option :written, default: proc { false }, reader: :private
        option :cancelled, default: proc { false }, reader: :private
        option :answer, default: proc {}, reader: :private
        option :loss, default: proc {}, reader: :private
        option :kept, default: proc {}, reader: :private

        def_delegator :request, :id
        def_delegator :queue, :push, :deliver

        # Python wrote a line, so its window starts again.
        def_delegator :watchdog, :touch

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

        # The request its outermost caller waits on, up every request whose callback it was made within.
        def root
          parent ? parent.root : self
        end

        # Keeps the first error ending it from within, for its caller to raise after the reply: whether it kept this.
        def keep(error)
          lock.synchronize { (kept.nil? && !cancelled && answer.nil?).tap { |keeping| @kept = error if keeping } }
        end

        # Its last line: model calls to `report`, streamed values to its waiting caller's `stream`, silence the block's.
        def wait(stream = nil)
          while (item = take)
            next add(item.call) if item.is_a?(Wire::Progress)
            next stream&.call(item.value) if item.is_a?(Wire::Streamed)

            return answered(item)
          end

          answered(yield)
        end

        # The model calls still running at its reply, each given to `report` as it arrives, for at most `seconds`.
        def trail(seconds)
          ends = now + seconds

          late.times do
            item = take(ends)

            # One never heard is counted as one unread: which call it was cannot be told.
            break add(nil) unless item.is_a?(Wire::Progress)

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

          Ending.error(kept, ended, spend, id)
        end

        private

        # Its next line, waited for while Python writes; nil after a whole window of silence, or once `ends` has passed.
        def take(ends = Float::INFINITY)
          loop do
            item = queue.pop(timeout: [watchdog.remaining, ends - now].min.clamp(0, nil))

            return item if item
            return unless watchdog.alive? && now < ends
          end
        end

        def now
          ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)
        end

        # A model call that ended; one Python or Ruby could not record has no call, and is counted until the end.
        def add(call)
          call ? meter.add(call) : meter.miss
          reporter.arrived(call)
        rescue StandardError
          # A listener's raise once no one waits for the request has nothing left to stop, so the follow goes on.
          raise unless stopped?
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
      end
    end
  end
end
