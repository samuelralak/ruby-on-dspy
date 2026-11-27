# frozen_string_literal: true

module DSPyRb
  module Runtime
    class Channel
      # Writes Ruby's lines to Python whole, or loses the channel, so Python is ended and never reads half a line.
      class Writer
        extend Dry::Initializer

        param :io, Wire::Types.Instance(IO), reader: :private

        # Takes why the channel is lost, and gives the loss that stands.
        option :lose, Wire::Types.Interface(:call), reader: :private
        option :writing, default: proc { Mutex.new }, reader: :private

        # Nil once the line is whole, after the block; else the loss. A Timeout or Thread#kill lands only while the
        # write waits on the pipe, and a line it cuts part-way loses the channel.
        def put(line, window)
          Thread.handle_interrupt(Object => :on_blocking) do
            writing.synchronize do
              loss = whole("#{line}\n", window)

              yield if loss.nil? && block_given?
              loss
            end
          end
        rescue IOError, SystemCallError => e
          lose.call("the request pipe is closed (#{e.class})")
        end

        # A write blocked on the pipe ends with IOError, as the pipe closes.
        def close
          io.close unless io.closed?
        end

        private

        def whole(data, window)
          sent = 0
          ends = now + window

          while sent < data.bytesize
            written = chunk(data.byteslice(sent..), ends)

            return lose.call("Python read no line within #{window} s") unless written

            sent += written
          end
        ensure
          cut if sent.between?(1, data.bytesize - 1)
        end

        def cut = Thread.handle_interrupt(Object => :never) { lose.call("a line was cut part-way") }

        # What the pipe took, 0 after waiting for room, or nil when the window passed with none.
        def chunk(rest, ends)
          written = io.write_nonblock(rest, exception: false)

          return written unless written == :wait_writable

          0 if io.wait_writable([ends - now, 0].max)
        end

        def now = ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)
      end
    end
  end
end
