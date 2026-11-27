# frozen_string_literal: true

module DSPyRb
  module Runtime
    # Many threads' requests over one Python's two pipes, each a flight that Python's lines for it go to.
    class Channel
      extend Dry::Initializer

      FORGOTTEN = "this channel is the parent process's: a forked child forgets it"

      option :reader, Wire::Types.Instance(IO), reader: :private
      option :writer, Wire::Types.Instance(IO), reader: :private
      option :limit, Wire::Types::Strict::Integer.constrained(gteq: 1), reader: :private

      # Each request's window: DSPy's defaults are known only once Python's welcome arrives on this channel.
      option :windows, Wire::Types.Interface(:for), default: proc { Deadline.new }, reader: :private

      option :on_loss, Wire::Types.Interface(:call).optional, default: proc {}, reader: :private
      option :flights, default: proc { Flights.new(limit) }, reader: :private
      option :pipe, default: proc { Writer.new(writer, lose: method(:lose)) }, reader: :private
      option :ids, default: proc { Mutex.new }, reader: :private
      option :last_id, default: proc { 0 }, reader: :private

      # Set in a forked child, whose copy touches neither its parent's ends nor its locks.
      option :forgotten, default: proc { false }, reader: :private

      # Declared last, so everything it reads exists.
      option :listener, default: proc { listen }, reader: :private

      # The welcome brings DSPy's defaults for the windows.
      attr_writer :windows

      def limit=(limit)
        flights.limit = limit
      end

      def lost? = !flights.lost.nil?

      # A missed window loses the channel: the request may still be running in Python.
      def ask(shape, report: nil, serve: nil, **fields)
        raise Unavailable, FORGOTTEN if forgotten

        flight = flight_for(shape, fields, report:, serve:)

        flights.admit(flight)
        post(flight)
        received(flight.wait { lose("no reply within #{flight.window} s") }, flight)
      ensure
        settle(flight) if flight
      end

      def drain(grace) = flights.drain(grace)

      # Python reads the end of its input, and each request still in flight fails at once.
      def close
        flights.lose("the channel is closed")
        pipe.close
      end

      # A forked child's copy closes without a lock or a write, since a parent's thread may hold either.
      def forget
        @forgotten = true

        [reader, writer].each { _1.close unless _1.closed? }
      end

      # A line of Python's, for the request it belongs to.
      def deliver(id, item) = flights[id]&.deliver(item)

      def flight(id) = flights[id]

      # Writes a line Python answers nothing to, such as a callback's answer; once Python has gone, nothing is written.
      def notify(message, window)
        pipe.put(Wire.write(message), window) unless forgotten || lost?
      end

      def lose(reason)
        on_loss&.call(self) if flights.lose(reason)

        flights.lost
      end

      private

      # Started in a fiber with no storage, so the reader holds no caller's context for good.
      def listen = Fiber.new(storage: {}) { Thread.new { Listener.new(reader, channel: self).read } }.resume

      # A plain counter under a lock: an Enumerator cannot be advanced from more than one thread.
      def next_id = ids.synchronize { @last_id += 1 }

      def flight_for(shape, fields, **)
        request = shape.new(id: next_id, **fields)

        Flight.new(request, window: windows.for(shape, fields), pooled: pooled?(shape, fields), **)
      end

      # A request made while serving a callback takes no pool thread: Python serves it on the thread that waits.
      def pooled?(shape, fields) = !fields.key?(:within) && Wire::POOLED.include?(shape)

      def post(flight)
        loss = pipe.put(Wire.write(flight.request), flight.window) { flight.written! }

        raise Unavailable, loss.reason if loss
      end

      def received(item, flight)
        raise Unavailable, item.reason if item.is_a?(Values::Loss)
        raise Malformed, item.reason if item.is_a?(Values::Fault)

        flight
      end

      # Its reply frees its slot; a request left without one is cancelled, its slot held until the reply.
      def settle(flight)
        Thread.handle_interrupt(Object => :never) do
          if flight.answered?
            flights.release(flight)
            flight.late? ? follow(flight) : flights.drop(flight)
          elsif flight.written? && !lost?
            cancel(flight)
          else
            flights.drop(flight)
          end
        end
      end

      def cancel(flight)
        follow(flight)

        Thread.handle_interrupt(Object => :immediate) { notify(Wire::Cancel.new(of: flight.id), flight.window) }
      end

      def follow(flight)
        Thread.new(flight) { followed(_1) }
      rescue ThreadError
        lose("Ruby could not start a thread to follow a request (ThreadError)")
        flights.drop(flight)
      end

      # Its reply and late model calls, taken on a thread of their own: a missed window still loses the channel.
      def followed(flight)
        Thread.current.report_on_exception = false
        flight.wait { lose("no reply within #{flight.window} s") } unless flight.answered?
        flights.release(flight)
        flight.trail
      ensure
        flights.drop(flight)
      end
    end
  end
end
