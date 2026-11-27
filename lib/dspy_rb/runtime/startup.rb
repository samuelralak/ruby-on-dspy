# frozen_string_literal: true

module DSPyRb
  module Runtime
    # Starts a Python, spawned or a host's, and checks its welcome.
    module Startup
      class << self
        def start(threads:, env:, attach:) = attach ? attached(attach) : spawned(threads, env)

        private

        def spawned(threads, env)
          requests, writer = IO.pipe(Encoding::UTF_8)
          reader, replies = IO.pipe(Encoding::UTF_8)
          child = Child.spawn(env, threads, requests, replies)
          # A lost child is ended in the background, so the caller learns of the loss at once.
          on_loss = ->(lost) { Thread.new { Python.finish(lost, child) } }

          greeted(Channel.new(reader:, writer:, limit: threads, on_loss:), child)
        ensure
          requests&.close
          replies&.close
        end

        def attached(ends)
          reads, writes = ends.split(",").map { Integer(_1) }
          reader = IO.for_fd(reads, "r:UTF-8", autoclose: true)
          writer = IO.for_fd(writes, "w:UTF-8", autoclose: true)

          # The host passed them across exec; a process started here must not hold them too.
          [reader, writer].each { _1.close_on_exec = true }

          greeted(Channel.new(reader:, writer:, limit: 1), nil)
        end

        def greeted(channel, child)
          welcome = channel.ask(Wire::Hello, deadline: Deadline::HELLO, protocol: Wire::PROTOCOL)

          check(welcome, child)
          channel.limit = welcome.host.threads unless child
          Python.new(channel, welcome, child:)
        rescue StandardError
          Python.finish(channel, child)
          raise
        end

        def check(welcome, child)
          raise Wire.error_for(welcome) unless welcome.is_a?(Wire::Welcome)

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
