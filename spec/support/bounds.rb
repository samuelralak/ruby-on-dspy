# frozen_string_literal: true

require "timeout"

# A spec's waits, each within a bound.
module Support
  # Seconds a spec waits for any one thing before it fails, so a mistake fails the run and never hangs it.
  WAIT = 10

  # Seconds for a first data load, which imports pandas and Hugging Face's datasets: seconds alone, more under load.
  LOADING = 60

  # A thread whose value is waited for within a bound.
  class Bounded < Thread
    def value(seconds = WAIT)
      # Thread#raise would raise in this thread, not in its caller.
      Kernel.raise "no value within #{seconds} s" unless join(seconds)

      super()
    end
  end

  module_function

  # The example reads the error, so the thread does not report it.
  def quietly(&work)
    Bounded.new do
      Thread.current.report_on_exception = false
      work.call
    end
  end

  # Polls, since a process's end and a provider's request each come in their own time.
  def wait_until(seconds = 10)
    ends = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds

    until yield
      raise "not within #{seconds} s" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > ends

      sleep 0.05
    end
  end

  # The next line `io` gives, or a failure once the seconds pass without one.
  def line(io, seconds = WAIT)
    Timeout.timeout(seconds, Timeout::Error, "no line within #{seconds} s") { io.gets }
  end

  # The status a process exits with, or a failure once the seconds pass without it.
  def exited(pid, seconds = WAIT)
    status = nil

    wait_until(seconds) { status = Process.wait2(pid, Process::WNOHANG)&.last }

    status
  end

  def running?(pid)
    Process.kill(0, pid)
    true
  rescue Errno::ESRCH
    false
  end
end
