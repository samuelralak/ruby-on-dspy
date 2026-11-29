# frozen_string_literal: true

module Support
  # A real host the spec attaches to, python/tests/stopping_host.py: DSPy's Python serving through dspy_rb.serve on one
  # thread, whose LM's own callback stops the first call, which so keeps the one permit.
  module PythonHost
    class << self
      def included(group)
        group.around do |example|
          host, ends = PythonHost.start

          fresh_python(attach: ends, lm: DSPyRb::LM.host(:task), &example)
        ensure
          PythonHost.ended(host) if host
        end
      end

      # The host's process, given its ends of two pipes; Ruby's ends, which the attachment owns by their numbers.
      def start
        reads, python_writes = IO.pipe
        python_reads, writes = IO.pipe
        ends = [python_reads, python_writes].map(&:fileno)
        script = File.join(ROOT, "python", "tests", "stopping_host.py")
        command = [DSPyRb::Setup::Environment.python, "-I", script, *ends.map(&:to_s), "#{Support.provider}/v1"]
        host = Process.spawn(Support::HUGGING_FACE, *command, **ends.to_h { [_1, _1] })

        [python_reads, python_writes].each(&:close)

        [reads, writes].each { _1.autoclose = false }

        [host, "#{reads.fileno},#{writes.fileno}"]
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
