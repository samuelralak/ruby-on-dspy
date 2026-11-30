# frozen_string_literal: true

module DSPyRb
  module Execution
    # The Values::Context in force on this fiber, and the requests and callbacks that go by it.
    module Context
      KEY = :dspy_rb_context

      class << self
        def current
          Fiber[KEY] || Values::Context::NONE
        end

        def within(context)
          outer = Fiber[KEY]

          Fiber[KEY] = context
          yield
        ensure
          Fiber[KEY] = outer
        end

        def capture(&block)
          captured = current

          proc { |*arguments| within(captured) { block.call(*arguments) } }
        end

        # Asks the callback's own channel while one is served, never this process's Python, which may be another.
        def ask(shape, serve: nil, **)
          context = current
          report = ->(call, &stop) { listened(context, call, stop) }

          (context.callback || Runtime::Registry.current).ask(shape, report:, serve: serve && serving(serve), **)
        end

        # The reply of the kind asked for, to a request that spends nothing; any other end is raised.
        def reply(shape, kind, **)
          exchange = ask(shape, **)

          raise exchange.error unless exchange.reply.is_a?(kind)

          exchange.reply
        end

        # A callback's code runs as asked: under its callback, outside any program, on a copy of the asker's storage.
        def serving(handler)
          asked = current
          storage = Fiber.current.storage

          lambda do |callback, message|
            context = asked.new(callback:, collector: nil)

            Fiber.new(storage:) { within(context) { returned(handler.call(message)) } }.resume
          rescue UncaughtThrowError => e
            # A throw cannot leave its fiber, so one for the callback's own catch is thrown again outside it.
            throw(e.tag, e.value)
          end
        end

        private

        # Every listener takes the call, though one raises; the first raise stops the call at once, and is raised last.
        def listened(context, call, stop)
          first = nil

          context.on_call.each do |listener|
            listener.call(call)
          rescue StandardError => e
            next if first

            first = e

            context.collector&.hold(e)
            stop&.call(e)
          end

          raise first if first
        end

        # A Prediction crosses as its outputs, which DSPy reads as its own; any other value as itself.
        def returned(value)
          value.is_a?(Values::Prediction) ? { prediction: value.to_h } : { value: }
        end
      end
    end
  end
end
