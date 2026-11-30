# frozen_string_literal: true

module DSPyRb
  module Runtime
    class Channel
      # Gives a request's model calls to its listeners as each arrives, and each its gates let go that never went.
      class Reporter
        extend Dry::Initializer

        # Takes each call and the request its outermost caller waits on; none for a request with no listeners.
        param :report, Wire::Types.Interface(:call).optional, reader: :private
        param :root, Wire::Types.Interface(:keep), reader: :private

        option :lock, default: proc { Mutex.new }, reader: :private
        option :kept, default: proc { {} }, reader: :private
        option :closed, default: proc { false }, reader: :private

        # Set once a call arrives unread, so which of those kept it was cannot be told.
        option :blurred, default: proc { false }, reader: :private

        def arrived(call)
          lock.synchronize { call ? kept.delete(call.id) : @blurred = true }

          report&.call(call, root) if call
        end

        # Whether calls let go are kept, yet to arrive or be reported unsent.
        def keeping?
          lock.synchronize { kept.any? }
        end

        # Kept until it arrives, else reported at once, since a request that has ended sends nothing more.
        def admit(pending)
          held = lock.synchronize { kept[pending.id] = pending unless closed }

          unsent(pending) unless held
        end

        # Its request has ended: each call kept never went, once every call sent was heard and none went unrecorded.
        def close(reply)
          left = lock.synchronize do
            @closed = true
            ended = kept.values

            kept.clear
            !blurred && counted?(reply) ? ended : []
          end

          left.each { unsent(_1) }
        end

        def unsent(pending)
          report&.call(pending.unsent, root)
        rescue StandardError
          # Kept as a listener's raise at any call is; a call never sent was stopped already, or its request ended.
          nil
        end

        private

        # A reply that counts no call unrecorded, where a loss or an unreadable reply counts nothing at all.
        def counted?(reply)
          reply.is_a?(Wire::Shape) && (!reply.respond_to?(:unrecorded) || reply.unrecorded.zero?)
        end
      end
    end
  end
end
