# frozen_string_literal: true

require "English"

module DSPyRb
  module Runtime
    class Channel
      # Serves one of Python's callbacks on a thread of its own, and always answers it, by Python's id.
      class Callback
        extend Dry::Initializer

        # What ends its request, as only KeyboardInterrupt and SystemExit escape DSPy's handlers in Python.
        FATAL = [SignalException, SystemExit, NoMemoryError].freeze

        # Thrown by a request's serve for a callback it takes not, refused as a request's that takes none is.
        UNSERVED = :dspy_rb_unserved

        # Only a guard against a gate that hangs, since a gate answers at once from what the app already holds.
        BOUND = 60

        param :id, Wire::Types::Id
        option :channel, Wire::Types.Instance(Channel), reader: :private

        # The Ruby request it serves, as its line names it.
        option :request, Wire::Types::Id.optional, default: proc {}, reader: :private
        option :message, Wire::Types.Instance(Wire::Shape).optional, default: proc {}, reader: :private

        # Why it is answered without running: its line could not be read.
        option :refusal, Wire::Types::Text.optional, default: proc {}, reader: :private

        # Given itself as the thread's argument, so the thread serves this callback whatever the reader takes next.
        def start
          Thread.new(self, &:serve)
        end

        # A pooled request goes to the Python thread waiting for it, its spend counted in this request's.
        def ask(shape, **)
          return channel.ask(shape, **) unless Wire::POOLED.include?(shape)

          channel.ask(shape, within: id, parent: request && channel.exchange(request), **)
        end

        def serve
          Thread.current.report_on_exception = false
          exchange = request && channel.exchange(request)

          # Its answer is written though the thread is killed or raised into; the Ruby code alone is interruptible.
          Thread.handle_interrupt(Object => :never) do
            answer = Thread.handle_interrupt(Object => :immediate) { run(exchange) }
          ensure
            channel.notify(answer || failed(exchange, $ERROR_INFO))
          end
        end

        private

        def run(exchange)
          return refused(refusal) if refusal
          return refused("no request #{request} waits for this callback") if exchange.nil? || exchange.stopped?
          return gated(exchange) if message.is_a?(Wire::GateCall)

          served(exchange)
        end

        def served(exchange)
          answer = exchange.serve && catch(UNSERVED) { Wire::Returned.new(id:, **exchange.serve.call(self, message)) }

          answer || refused("request #{request} takes no callbacks")
        end

        # Let go, or refused: a gate's raise, or no answer within BOUND, stops the outermost request at once.
        def gated(exchange)
          asking = Thread.new(exchange) { asked(_1) }

          raise Error, "a gate gave no answer within #{BOUND} s; the call was not sent" unless asking.join(BOUND)

          asking.value
        rescue StandardError => e
          channel.stop(exchange.root, e)
          raise
        end

        # On a thread of its own, so a gate's code is never cut short.
        def asked(exchange)
          Thread.current.report_on_exception = false
          served(exchange)
        end

        def refused(reason)
          raised(Error.name, reason, fatal: true)
        end

        def failed(exchange, error)
          return raised("Thread", "the callback's thread was killed", fatal: true) unless error

          fatal = FATAL.any? { error.is_a?(_1) }

          exchange&.keep(error) if fatal
          raised(error.class.name || error.class.inspect, error.message, fatal:, of: of(error))
        end

        # The nested request whose own Python exception Python raises in this one's place.
        def of(error)
          case error
          when Cancelled, DSPyError then error.request
          end
        end

        def raised(ruby_class, message, fatal:, of: nil)
          text = message.encode(Encoding::UTF_8, invalid: :replace, undef: :replace).scrub
          error = Wire::RubyFailure.new({ ruby_class:, message: text, fatal:, of: }.compact)

          Wire::Raised.new(id:, error:)
        end
      end
    end
  end
end
