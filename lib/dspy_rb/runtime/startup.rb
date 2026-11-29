# frozen_string_literal: true

module DSPyRb
  module Runtime
    # Starts a Python, spawned or a host's, and checks its welcome.
    module Startup
      class << self
        def start(threads:, env:, logging:, attach:)
          attach ? attached(attach) : spawned(threads, env, logging)
        end

        private

        def spawned(threads, env, logging)
          requests, writer = IO.pipe(Encoding::UTF_8)
          reader, replies = IO.pipe(Encoding::UTF_8)
          child = Child.spawn(env, requests, replies, threads:, logging:)

          # A lost child is ended in the background, so the caller learns of the loss at once.
          on_loss = ->(lost) { Thread.new { Python.finish(lost, child) } }

          greeted(Channel.new(replies: reader, requests: writer, limit: threads, on_loss:), child)
        ensure
          requests&.close
          replies&.close
        end

        def attached(attachment)
          reader, writer = attachment.open

          greeted(Channel.new(replies: reader, requests: writer, limit: 1), nil)
        end

        # Ended unless greeted, whatever stops the greeting: a Timeout raises no StandardError inside its block.
        def greeted(channel, child)
          greeting = channel.ask(Wire::Hello, protocol: Wire::PROTOCOL)
          welcome = greeting.reply

          check(greeting, child)
          channel.windows = Channel::Deadline.new(welcome)
          channel.limit = welcome.host.threads unless child
          python = Python.new(channel, welcome, child:)
        ensure
          Python.finish(channel, child) unless python
        end

        def check(greeting, child)
          welcome = greeting.reply

          raise greeting.error unless welcome.is_a?(Wire::Welcome)

          served = [welcome.protocol, welcome.package, welcome.dspy, welcome.python[/\A\d+\.\d+/]]
          wanted = [Wire::PROTOCOL, VERSION, DSPY_VERSION, PYTHON_VERSION]

          if served != wanted
            raise SetupError, "#{offered(*served)}, but this gem needs #{offered(*wanted)}: run `dspy-rb setup`"
          end

          raise SetupError, "the host's welcome names no host settings" unless child || welcome.host
        end

        def offered(protocol, package, dspy, python)
          "protocol #{protocol}, dspy-rb #{package} and DSPy #{dspy} on Python #{python}"
        end
      end
    end
  end
end
