# frozen_string_literal: true

module DSPyRb
  module Runtime
    class Channel
      # Writes Ruby's lines to Python whole, or loses the channel when Python takes none of a line for a stall bound.
      class Writer
        extend Dry::Initializer

        # Python's reader drains the pipe while it lives, so a Python that takes no byte for this long is stuck.
        STALL = 30

        # The longest a write waits on a full pipe before it looks again, which bounds how long a close waits for it.
        PAUSE = 0.5

        param :io, Wire::Types.Instance(IO), reader: :private

        # Takes why the channel is lost, and gives the loss that stands.
        option :lose, Wire::Types.Interface(:call), reader: :private
        option :writing, default: proc { Mutex.new }, reader: :private

        # Nil once the line is whole, after the block; else the loss. Only the wait for another thread's line can be
        # interrupted: a Timeout or Thread#kill that lands while this line is written takes effect once it is whole.
        def put(line)
          writing.synchronize do
            Thread.handle_interrupt(Object => :never) do
              loss = whole("#{line}\n")

              yield if loss.nil? && block_given?
              loss
            end
          end
        rescue IOError, SystemCallError => e
          # A close from another thread reaches a write here, once its line is done with.
          lose.call("the request pipe is closed (#{e.class})")
        end

        # A write waiting on the pipe ends with IOError within a pause, as the pipe closes.
        def close
          io.close unless io.closed?
        end

        private

        def whole(data)
          sent = 0
          ends = now + STALL

          while sent < data.bytesize
            written = chunk(data.byteslice(sent..), ends)

            return lose.call("Python read nothing for #{STALL} s") unless written

            # Each byte Python takes starts the bound again: only a Python that has stopped reading loses the channel.
            ends = now + STALL if written.positive?
            sent += written
          end
        rescue IOError, SystemCallError => e
          # Lost here, inside the mask, since a Timeout waiting at its end would take this error's place.
          lose.call("the request pipe is closed (#{e.class})")
        end

        # What the pipe took; 0 after a pause on a full pipe; nil once the stall bound has passed with no room.
        def chunk(rest, ends)
          written = io.write_nonblock(rest, exception: false)

          return written unless written == :wait_writable

          0 if io.wait_writable([ends - now, PAUSE].min.clamp(0..)) || now < ends
        end

        def now
          ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)
        end
      end
    end
  end
end
