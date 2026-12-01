# frozen_string_literal: true

require "io/nonblock"

module DSPyRb
  module Runtime
    # The spawned Python's operating-system process.
    class Child
      extend Dry::Initializer

      STOP_WAIT = 5

      param :pid, Wire::Types::Strict::Integer

      # How long it is given to end on its own, then after TERM, before KILL.
      option :stop_wait, Wire::Types::Number, default: proc { STOP_WAIT }, reader: :private

      # Nothing else would reap it when it dies.
      option :reaper, default: proc { ::Process.detach(pid) }, reader: :private

      # A forked worker never stops its parent's Python.
      option :owner, default: proc { ::Process.pid }, reader: :private

      def self.spawn(env, requests, replies, threads:, logging:)
        # IO.pipe's ends are non-blocking: the child would read an idle pipe as its end and cut a long reply.
        requests.nonblock = false
        replies.nonblock = false
        flags = ["--threads", threads.to_s, logging ? "--logging" : "--no-logging"]

        # Unbuffered, so a line DSPy prints reaches the app's stderr as it does, the wire's own pipes untouched.
        command = [Setup::Environment.python, "-I", "-u", "-m", "dspy_rb", *flags]
        ends = { Wire::REQUESTS_FD => requests, Wire::REPLIES_FD => replies, in: File::NULL, out: :err }

        new(::Process.spawn(env.variables, *command, ends))
      end

      def stop
        return unless owner == ::Process.pid

        ::Process.kill("TERM", pid) unless reaper.join(stop_wait)
        ::Process.kill("KILL", pid) unless reaper.join(stop_wait)
        reaper.join
      rescue Errno::ESRCH
        nil
      end
    end
  end
end
