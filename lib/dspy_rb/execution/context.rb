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
          report = ->(call) { listened(context, call) }

          (context.callback || Runtime::Registry.current).ask(shape, report:, serve: serve && serving(serve), **)
        end

        # The reply of the kind asked for, to a request that spends nothing; any other end is raised.
        def reply(shape, kind, **)
          exchange = ask(shape, **)

          raise exchange.error unless exchange.reply.is_a?(kind)

          exchange.reply
        end

        # A callback's Ruby code runs as its request was asked: under that callback, outside any program's collector.
        def serving(handler)
          asked = current

          ->(callback, message) { within(asked.new(callback:, collector: nil)) { returned(handler.call(message)) } }
        end

        private

        # Every listener takes the call, though one raises; then the first raise is raised, and stops its program too.
        def listened(context, call)
          first = nil

          context.on_call.each do |listener|
            listener.call(call)
          rescue StandardError => e
            first ||= e
          end

          return unless first

          context.collector&.hold(first)

          raise first
        end

        # A Prediction crosses as its outputs, which DSPy reads as its own; any other value as itself.
        def returned(value)
          value.is_a?(Values::Prediction) ? { prediction: value.to_h } : { value: }
        end
      end
    end
  end
end
