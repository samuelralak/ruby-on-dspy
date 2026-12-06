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

        param :id, Wire::Types::Id
        option :channel, Wire::Types.Instance(Channel), reader: :private

        # The Ruby request it serves, as its line names it.
        option :request, Wire::Types::Id.optional, default: proc {}, reader: :private
        option :message, Wire::Types.Instance(Wire::Shape).optional, default: proc {}, reader: :private

        # Why it is answered without running: its line could not be read.
        option :refusal, Wire::Types::Text.optional, default: proc {}, reader: :private

        # Each call made within it: its request, its inputs as the caller holds them, and as they were sent.
        option :calls, default: proc { [] }, reader: :protected
        option :lock, default: proc { Mutex.new }, reader: :protected

        # What its calls' inputs became, worked out as its code returns or raises.
        option :ended, default: proc { [] }, reader: :private

        # Given itself as the thread's argument, so the thread serves this callback whatever the reader takes next.
        def start
          Thread.new(self, &:serve)
        end

        # A pooled request goes to the Python thread waiting for it, its spend counted in this request's.
        def ask(shape, **)
          return channel.ask(shape, **) unless Wire::POOLED.include?(shape)

          channel.ask(shape, within: id, parent: request && channel.exchange(request), **)
        end

        # Keeps a call's inputs, so its answer sends back what its code changes in them after.
        def gave(request, inputs, sent)
          lock.synchronize { calls << [request, inputs, sent] }
        end

        # A nested callback's calls, kept as this one's too, so its answer sends back what changed after them.
        def adopt(nested)
          nested.lock.synchronize { nested.calls.dup }.each { gave(*_1) }
        end

        def serve
          Thread.current.report_on_exception = false
          exchange = request && channel.exchange(request)

          # Its answer is written though the thread is killed or raised into; the Ruby code alone is interruptible.
          Thread.handle_interrupt(Object => :never) do
            answer = Thread.handle_interrupt(Object => :immediate) { run(exchange) }
          ensure
            channel.notify(ending(answer || failed(exchange, $ERROR_INFO)))
          end
        end

        private

        # Without what changed when JSON can't write its line, so the answer goes.
        def ending(answer)
          return answer if ended.empty?

          answer.new(ended:).tap { Wire.write(_1) }
        rescue StandardError
          answer
        end

        # Each Array and Hash its calls were given and its code changed after, as it ended, once with every holder.
        def changed
          holders.filter_map do |item, inputs|
            # Marked text is left as sent, as a call refuses it (execution/inputs.rb:30); so is what can't be sent.
            next if Values::Types.marked?(item)

            typed = Values::Types.typed(value: item)

            Wire::Ended.new({ inputs:, value: Values::Types.carried(item), typed: }.compact)
          rescue StandardError, ScriptError, SystemStackError
            nil
          end
        end

        # Each Array and Hash changed since its call, with the inputs holding it; eql?, as Python tells 2.0 from 2.
        def holders
          lock.synchronize { calls.dup }.each_with_object({}.compare_by_identity) do |(request, inputs, sent), found|
            inputs.each do |name, item|
              next unless (item in ::Array | ::Hash) && !Values::Types.carried(item).eql?(sent[name])

              (found[item] ||= []) << { request:, name: name.to_s }
            rescue StandardError, ScriptError, SystemStackError
              nil
            end
          end
        end

        def run(exchange)
          return refused(refusal) if refusal
          return refused("no request #{request} waits for this callback") if exchange.nil? || exchange.stopped?
          return gated(exchange) if message.is_a?(Wire::GateCall)

          served(exchange)
        ensure
          @ended = changed
        end

        def served(exchange)
          answer = exchange.serve && catch(UNSERVED) { Wire::Returned.new(id:, **exchange.serve.call(self, message)) }

          answer || refused("request #{request} takes no callbacks")
        end

        def gated(exchange)
          Gate.new(exchange, message.pending, channel:).ask { served(exchange) }
        end

        def refused(reason)
          raised(Error.name, reason, fatal: true)
        end

        def failed(exchange, error)
          return raised("Thread", "the callback's thread was killed", fatal: true) unless error

          fatal = FATAL.any? { error.is_a?(_1) }

          exchange&.keep(error) if fatal
          raised(error.class.name || error.class.inspect, message_of(error), fatal:, of: of(error))
        end

        # Its message, or none where its own to_s fails, so Python is answered whatever the exception does.
        def message_of(error)
          error.message.to_s
        rescue StandardError, SystemStackError
          ""
        end

        # The nested request whose own Python exception Python raises in this one's place.
        def of(error)
          case error
          when Cancelled, DSPyError then error.request
          end
        end

        def raised(ruby_class, message, fatal:, of: nil)
          text = message.encode(Encoding::UTF_8, invalid: :replace, undef: :replace).scrub

          # DSPy shows both to the model as a tool's result (dspy/predict/react.py:251).
          text = Values::Types.marked("the exception's message") if Values::Types.marked?(text)
          ruby_class = Error.name if Values::Types.marked?(ruby_class)
          error = Wire::RubyFailure.new({ ruby_class:, message: Secrets.redacted(text), fatal:, of: }.compact)

          Wire::Raised.new(id:, error:)
        end
      end
    end
  end
end
