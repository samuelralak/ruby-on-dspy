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
        def ask(shape, serve: nil, **fields)
          context = current
          gates = gates(context, shape)
          report = reporting(context, gates)

          # Python asks a gated request's gates before each model call it makes.
          fields = { **fields, gated: true } if gates

          (context.callback || Runtime::Registry.current).ask(shape, report:, serve: served(serve, gates), **fields)
        end

        # The reply of the kind asked for, to a request that spends nothing; any other end is raised.
        def reply(shape, kind, **)
          exchange = ask(shape, **)

          raise exchange.error unless exchange.reply.is_a?(kind)

          exchange.reply
        end

        # A callback's Ruby code runs as asked: under its callback, outside any program, in the asker's state.
        def serving(handler, gating: false)
          asked = current
          storage = stored

          lambda do |callback, message|
            served = asked.serving(callback, gating, (message.in_force if message.respond_to?(:in_force)))
            value = carried(storage) { within(served) { hooked(asked.around, gating) { handler.call(message) } } }

            Values::Types.returned(value, "this #{message.kind}'s result")
          ensure
            # Its calls are in its asker's trace too, which DSPy reads as that one ends (dspy/predict/predict.py:251).
            asked.callback&.adopt(callback)
          end
        end

        private

        # Around a gate, its refusal is raised whatever a hook rescued; around other code, a hook is plain Ruby.
        def hooked(hooks, gating, &)
          gating ? Around.guarded(hooks, &) : Around.run(hooks, &)
        end

        # Listeners take a call as asked: on a thread of the gem's own, under the asker's around hooks and storage.
        def reporting(context, gates)
          asker = Thread.current

          # A gated request's call never sent may be reported on a callback's thread; a late call's copies the storage.
          storage = gates ? stored : {}

          lambda do |call, &stop|
            next listened(context, call, stop) if Thread.current == asker

            carried(storage) { Around.run(context.around) { listened(context, call, stop) } }
          end
        end

        # The gates in force for a request that may call a model: its context's, else the default; nil when none.
        def gates(context, shape)
          return unless Wire::CALLED.include?(shape)
          raise Error, "a gate cannot make model calls" if context.gating

          gates = context.before_call.empty? ? [DSPyRb.config.before_call].compact : context.before_call

          gates unless gates.empty?
        end

        # A gated request's gate calls go to its gates, any model call made in them refused; the rest to its Ruby code.
        def served(serve, gates)
          handler = serve && serving(serve)

          return handler unless gates

          gate = serving(asking(gates, current.collector), gating: true)

          lambda do |callback, message|
            next gate.call(callback, message) if message.is_a?(Wire::GateCall)

            handler ? handler.call(callback, message) : throw(Runtime::Channel::Callback::UNSERVED)
          end
        end

        # Each gate in turn, outermost first; the first to raise refuses the call, and those inside it are not asked.
        def asking(gates, collector)
          lambda do |message|
            gates.each { _1.call(message.pending) }

            nil
          rescue StandardError => e
            # Held at once, as a listener's raise is, so a later raise at the call's unsent report is not the first.
            collector&.hold(e)
            raise
          end
        end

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

        # The asker's fiber storage on this thread while the block runs, and the thread's own after, whatever it set.
        def carried(storage)
          own = stored

          begin
            storage.each { |key, value| Fiber[key] = value }

            yield
          ensure
            (stored.keys | own.keys).each { Fiber[_1] = own[_1] }
          end
        end

        # A copy of this fiber's storage: Ruby 3.3 and later give nil for a fiber that has stored nothing.
        def stored
          Fiber.current.storage.to_h
        end
      end
    end
  end
end
