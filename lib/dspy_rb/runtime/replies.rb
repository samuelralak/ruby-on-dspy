# frozen_string_literal: true

module DSPyRb
  module Runtime
    # The reply pipe, read on a thread of its own: each reply to its request, until a line or a fault ends it.
    class Replies
      extend Dry::Initializer

      param :reader, Wire::Types.Instance(IO), reader: :private

      # Takes a request's id and its reply.
      option :deliver, Wire::Types.Interface(:call), reader: :private

      # Takes why the reading ended; only the first reason counts.
      option :lose, Wire::Types.Interface(:call), reader: :private

      def read
        lose.call(take_lines)
      rescue StandardError => e
        lose.call("the reply reader failed (#{e.class})")
      ensure
        # Whatever ended the reading, no caller waits for a reply it will never deliver.
        lose.call("the reply reader stopped")
      end

      private

      def take_lines
        while (line = reader.gets)
          reason = take(line)

          return reason if reason
        end

        "the Python process ended; its stderr says why"
      end

      # A line that names no request is why the reading ends; one that does goes to that request alone.
      def take(line)
        reply = Wire.read(line)

        # Python could not read a request line at all: the two sides no longer agree.
        return "Python could not read a request: #{reply.reason}" if reply.id.nil?

        deliver.call(reply.id, reply)
        nil
      rescue Wire::Invalid => e
        return e.message unless e.request

        # Raised first by its caller, so the backtrace is the caller's.
        deliver.call(e.request, Wire::Invalid.new(e.message, e.request))
        nil
      end
    end
  end
end
