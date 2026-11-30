# frozen_string_literal: true

module DSPyRb
  module Runtime
    # Requests from many threads over one Python's two pipes, each an exchange with every line Python writes for it.
    class Channel
      extend Dry::Initializer

      FORGOTTEN = "this channel is the parent process's: a forked child forgets it"

      # How long Python may write nothing while a request is open: it writes an alive line each interval meanwhile, so
      # only a frozen or lost Python stays silent this long, never a stall of its GIL or a slow write.
      WINDOW = 30 * Wire::ALIVE_INTERVAL

      # Hello's own, since Python writes nothing until it has loaded DSPy and read the hello.
      HELLO = 120

      # The end Ruby reads Python's lines from, and the end it writes its own to.
      option :replies, Wire::Types.Instance(IO), reader: :private
      option :requests, Wire::Types.Instance(IO), reader: :private
      option :limit, Wire::Types::Strict::Integer.constrained(gteq: 1), reader: :private

      # How long Python may write nothing while a request is open.
      option :window, Wire::Types::Number, default: proc { WINDOW }, reader: :private

      option :on_loss, Wire::Types.Interface(:call).optional, default: proc {}, reader: :private
      option :traffic, default: proc { Traffic.new(limit) }, reader: :private
      option :writer, default: proc { Writer.new(requests, lose: method(:lose)) }, reader: :private
      option :settler, default: proc { Settler.new(traffic, channel: self) }, reader: :private
      option :numbering, default: proc { Mutex.new }, reader: :private
      option :last_id, default: proc { 0 }, reader: :private

      # Set in a forked child, whose copy touches neither its parent's ends nor its locks.
      option :forgotten, default: proc { false }, reader: :private

      # Declared last, so everything it reads exists.
      option :listener, default: proc { listen }, reader: :private

      def limit=(limit)
        traffic.limit = limit
      end

      def lost?
        !traffic.lost.nil?
      end

      # A window with no line from Python loses the channel: Python is frozen or lost. `parent` is the exchange whose
      # callback it is made within.
      def ask(shape, report: nil, serve: nil, parent: nil, **fields)
        raise Unavailable.new(FORGOTTEN, Values::Spend.new) if forgotten

        exchange = exchange_for(shape, fields, report: report_for(report, parent), serve:, parent:)

        traffic.admit(exchange)
        post(exchange)

        exchange.wait { lose(silent(exchange)) }

        exchange
      ensure
        settler.settle(exchange) if exchange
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

      # Python wrote a line, so it is alive: every open request's window starts again.
      def heard
        traffic.touch
      end

      # Why a request's silent window loses the channel.
      def silent(exchange)
        "Python wrote nothing for #{exchange.window} s"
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

        Exchange.new(request, window: shape == Wire::Hello ? HELLO : window, pooled: pooled?(shape, fields), **)
      end

      # Within a callback, a listener's raise ends the outermost request too: its error kept there for its caller, its
      # cancel written before the raise unwinds the Ruby code, so Python reads it before the callback's answer.
      def report_for(report, parent)
        return report unless report && parent

        root = parent.root

        lambda do |call|
          report.call(call)
        rescue StandardError => e
          # Masked, as the settler's cancel is, so an interrupt cannot keep the error yet lose the cancel.
          Thread.handle_interrupt(Object => :never) { notify(Wire::Cancel.new(of: root.id)) if root.keep(e) }

          raise
        end
      end

      # A request made while serving a callback takes no pool thread: Python serves it on the thread that waits.
      def pooled?(shape, fields)
        !fields.key?(:within) && Wire::POOLED.include?(shape)
      end

      # A loss in the write reaches the exchange, admitted already, as its last line.
      def post(exchange)
        writer.put(Wire.write(exchange.request)) { exchange.written! }
      end
    end
  end
end
