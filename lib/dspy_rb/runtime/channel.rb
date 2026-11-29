# frozen_string_literal: true

module DSPyRb
  module Runtime
    # Requests from many threads over one Python's two pipes, each an exchange with every line Python writes for it.
    class Channel
      extend Dry::Initializer

      FORGOTTEN = "this channel is the parent process's: a forked child forgets it"

      # The end Ruby reads Python's lines from, and the end it writes its own to.
      option :replies, Wire::Types.Instance(IO), reader: :private
      option :requests, Wire::Types.Instance(IO), reader: :private
      option :limit, Wire::Types::Strict::Integer.constrained(gteq: 1), reader: :private

      # Each request's window: DSPy's defaults are known only once Python's welcome arrives on this channel.
      option :windows, Wire::Types.Interface(:for), default: proc { Deadline.new }, reader: :private

      option :on_loss, Wire::Types.Interface(:call).optional, default: proc {}, reader: :private
      option :traffic, default: proc { Traffic.new(limit) }, reader: :private
      option :writer, default: proc { Writer.new(requests, lose: method(:lose)) }, reader: :private
      option :numbering, default: proc { Mutex.new }, reader: :private
      option :last_id, default: proc { 0 }, reader: :private

      # Set in a forked child, whose copy touches neither its parent's ends nor its locks.
      option :forgotten, default: proc { false }, reader: :private

      # Declared last, so everything it reads exists.
      option :listener, default: proc { listen }, reader: :private

      # The welcome brings DSPy's defaults for the windows.
      attr_writer :windows

      def limit=(limit)
        traffic.limit = limit
      end

      def lost?
        !traffic.lost.nil?
      end

      # A missed window loses the channel: the request may still be running in Python. `parent` is the exchange whose
      # callback it is made within.
      def ask(shape, report: nil, serve: nil, parent: nil, **fields)
        raise Unavailable.new(FORGOTTEN, Values::Spend.new) if forgotten

        exchange = exchange_for(shape, fields, report:, serve:, parent:)

        traffic.admit(exchange)
        post(exchange)

        exchange.wait { lose("no reply within #{exchange.window} s") }

        exchange
      ensure
        settle(exchange) if exchange
      end

      def drain(grace)
        traffic.drain(grace)
      end

      # Python reads the end of its input, and each request still waiting fails at once.
      def close
        traffic.lose("the channel is closed")
        writer.close
      end

      # A forked child's copy closes without a lock or a write, since a parent's thread may hold either.
      def forget
        @forgotten = true

        [replies, requests].each { _1.close unless _1.closed? }
      end

      # A line of Python's, for the request it belongs to.
      def deliver(id, item)
        traffic[id]&.deliver(item)
      end

      def exchange(id)
        traffic[id]
      end

      # Writes a line Python answers nothing to, such as a callback's answer; once Python has gone, nothing is written.
      def notify(message)
        writer.put(Wire.write(message)) unless forgotten || lost?
      end

      def lose(reason)
        on_loss&.call(self) if traffic.lose(reason)

        traffic.lost
      end

      private

      # Started in a fiber with no storage, so the reader holds no caller's context for good.
      def listen
        Fiber.new(storage: {}) { Thread.new { Listener.new(replies, channel: self).read } }.resume
      end

      # A plain counter under a lock: an Enumerator cannot be advanced from more than one thread.
      def next_id
        numbering.synchronize { @last_id += 1 }
      end

      def exchange_for(shape, fields, **)
        request = shape.new(id: next_id, **fields)

        Exchange.new(request, window: windows.for(shape, fields), pooled: pooled?(shape, fields), **)
      end

      # A request made while serving a callback takes no pool thread: Python serves it on the thread that waits.
      def pooled?(shape, fields)
        !fields.key?(:within) && Wire::POOLED.include?(shape)
      end

      # A loss in the write reaches the exchange, admitted already, as its last line.
      def post(exchange)
        writer.put(Wire.write(exchange.request)) { exchange.written! }
      end

      # Its reply frees its slot; a request left without one is cancelled, its slot held until the reply.
      def settle(exchange)
        Thread.handle_interrupt(Object => :never) do
          if exchange.answered?
            traffic.release(exchange)
            exchange.late? ? follow(exchange) : traffic.drop(exchange)
          elsif exchange.written? && !lost?
            cancel(exchange)
          else
            traffic.drop(exchange)
          end
        end
      end

      # Written under settle's mask, so a second interrupt cannot drop it and leave Python spending for the request.
      def cancel(exchange)
        exchange.cancel!
        follow(exchange)
        notify(Wire::Cancel.new(of: exchange.id))
      end

      def follow(exchange)
        Thread.new(exchange) { followed(_1) }
      rescue ThreadError
        lose("Ruby could not start a thread to follow a request (ThreadError)")
        traffic.drop(exchange)
      end

      # Its reply and late model calls, taken on a thread of their own: a missed window still loses the channel.
      def followed(exchange)
        Thread.current.report_on_exception = false
        exchange.wait { lose("no reply within #{exchange.window} s") } unless exchange.answered?
        traffic.release(exchange)
        exchange.trail
      ensure
        traffic.drop(exchange)
      end
    end
  end
end
