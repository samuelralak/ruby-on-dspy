# frozen_string_literal: true

module Support
  # A real host the spec attaches to, python/tests/stopping_host.py: DSPy's Python serving through dspy_rb.serve on one
  # thread, or the group's `host_threads`, whose LM's own callback stops the first call, which so keeps one permit.
  module PythonHost
    class << self
      def included(group)
        group.around do |example|
          host, ends = PythonHost.start(example.metadata.fetch(:host_threads, 1))

          fresh_python(attach: ends, lm: DSPyRb::LM.host(:task), &example)
        ensure
          PythonHost.ended(host) if host
        end
      end

      # The host's process, given its ends of two pipes; Ruby's ends, which the attachment owns by their numbers.
      def start(threads)
        reads, python_writes = IO.pipe
        python_reads, writes = IO.pipe
        ends = [python_reads, python_writes].map(&:fileno)
        host = Process.spawn(Support::HUGGING_FACE, *command(ends, threads), **ends.to_h { [_1, _1] })

        [python_reads, python_writes].each(&:close)

        [reads, writes].each { _1.autoclose = false }

        [host, "#{reads.fileno},#{writes.fileno}"]
      end

      # Its script on the environment's Python, given its ends, the stand-in's address and its threads.
      def command(ends, threads)
        script = File.join(ROOT, "python", "tests", "stopping_host.py")

        [DSPyRb::Setup::Environment.python, "-I", script, *[*ends, "#{Support.provider}/v1", threads].map(&:to_s)]
      end

      # Ruby's end of input ends the host's serving, and so its process; one that outlives the bound is ended by its
      # pid.
      def ended(host)
        Support.exited(host)
      rescue RuntimeError
        Process.kill("KILL", host)
        Process.wait(host)
      end
    end
  end
end
