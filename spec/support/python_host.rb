# frozen_string_literal: true

module Support
  # A real host the spec attaches to: DSPy's Python serving through dspy_rb.serve on one thread, whose LM's own
  # callback stops the first call, which so keeps the one permit.
  module PythonHost
    SCRIPT = <<~PYTHON
      import os, sys
      import dspy
      from dspy.utils.callback import BaseCallback
      from dspy_rb import Channel, Hosting, serve

      class Stop(BaseException):
          pass

      class Stopping(BaseCallback):
          stopped = []

          def on_lm_start(self, call_id, instance, inputs):
              if not self.stopped:
                  self.stopped.append(call_id)
                  raise Stop("the cap is reached")

      requests, replies = int(sys.argv[1]), int(sys.argv[2])
      lm = dspy.LM("openai/gpt-4.1-mini", api_base=sys.argv[3], api_key="spec-openai-key", model_type="chat",
                   cache=False, num_retries=0, callbacks=[Stopping()])
      [os.set_blocking(end, True) for end in (requests, replies)]
      dspy.configure(adapter=dspy.ChatAdapter())
      serve(Channel.opened(requests, replies), Hosting(lms={"task": lm}, stops=(Stop,), deadline=1.0), threads=1)
    PYTHON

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
        command = [DSPyRb::Setup::Environment.python, "-I", "-c", SCRIPT, *ends.map(&:to_s), "#{Support.provider}/v1"]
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
