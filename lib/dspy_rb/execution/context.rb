# frozen_string_literal: true

module DSPyRb
  module Execution
    # The LM, adapter, listeners, collector and callback the requests made here go by.
    class Context < Dry::Struct
      schema schema.strict

      KEY = :dspy_rb_context

      attribute :lm, (Wire::LM | Wire::HostLM).optional
      attribute :adapter, Wire::Adapter.optional
      attribute :on_call, Wire::Types::Strict::Array.of(Wire::Types.Interface(:call))
      attribute :collector, Wire::Types.Instance(Collector).optional

      # The Python callback whose Ruby code runs here, whose channel this context's requests go to.
      attribute :callback, Wire::Types.Instance(Runtime::Callback).optional

      NONE = new(lm: nil, adapter: nil, on_call: [], collector: nil, callback: nil)

      class << self
        def current = Fiber[KEY] || NONE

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
      end

      # Asks the callback's own channel while one is served, never this process's Python, which may be another.
      def ask(shape, serve: nil, **)
        (callback || Runtime::Registry.current).ask(shape, report: method(:report), serve: serve && serving(serve), **)
      end

      # A callback's Ruby code runs as its request was asked: under that callback, and outside any program's collector.
      def serving(handler)
        ->(callback, message) { self.class.within(new(callback:, collector: nil)) { handler.call(message) } }
      end

      private

      def report(call) = on_call.each { _1.call(call) }
    end
  end
end
