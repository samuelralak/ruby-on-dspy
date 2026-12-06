# frozen_string_literal: true

module DSPyRb
  module Runtime
    # Spawns a Python and checks its welcome.
    module Startup
      class << self
        def start(threads:, env:, logging:, cache:)
          requests, writer = IO.pipe(Encoding::UTF_8)
          reader, replies = IO.pipe(Encoding::UTF_8)
          child = Child.spawn(env, requests, replies, threads:, logging:, cache:)

          # Ruby's copies of the child's ends, closed once it holds its own, so a child that dies ends its replies.
          [requests, replies].each(&:close)

          # A lost child is ended in the background, so the caller learns of the loss at once.
          on_loss = ->(lost) { Thread.new { Python.finish(lost, child) } }

          greeted(Channel.new(replies: reader, requests: writer, limit: threads, on_loss:), child)
        ensure
          requests&.close
          replies&.close
        end

        private

        # Ended unless greeted, whatever stops the greeting: a Timeout raises no StandardError inside its block.
        def greeted(channel, child)
          greeting = channel.ask(Wire::Hello, protocol: Wire::PROTOCOL)

          check(greeting)
          python = Python.new(channel, greeting.reply, child:)
        ensure
          Python.finish(channel, child) unless python
        end

        def check(greeting)
          welcome = greeting.reply

          raise greeting.error unless welcome.is_a?(Wire::Welcome)

          served = [welcome.protocol, welcome.package, welcome.dspy, welcome.python[/\A\d+\.\d+/]]
          wanted = [Wire::PROTOCOL, VERSION, DSPY_VERSION, PYTHON_VERSION]

          return if served == wanted

          raise SetupError, "#{offered(*served)}, but this gem needs #{offered(*wanted)}: run `ruby-on-dspy setup`"
        end

        def offered(protocol, package, dspy, python)
          "protocol #{protocol}, ruby-on-dspy #{package} and DSPy #{dspy} on Python #{python}"
        end
      end
    end
  end
end
