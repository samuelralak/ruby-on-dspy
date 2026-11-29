# frozen_string_literal: true

require "net/http"
require "open3"
require "timeout"
require "tmpdir"

# What the specs share.
module Support
  ROOT = File.expand_path("../..", __dir__)
  ENVIRONMENT = ENV.fetch("DSPY_RB_ENVIRONMENT", File.join(ROOT, "tmp", "environment"))
  KEYS = {
    "OPENAI_API_KEY" => "spec-openai-key",
    "ANTHROPIC_API_KEY" => "spec-anthropic-key",
    "GEMINI_API_KEY" => "spec-gemini-key"
  }.freeze

  # The run's own folder for every cache it makes, which the run removes, so nothing is written to the home folder.
  CACHES = File.join(Dir.tmpdir, "dspy-rb-specs-#{Process.pid}")

  # Hugging Face's datasets offline, to a cache of the run's own, and drawing no progress bars.
  HUGGING_FACE = {
    "HF_HOME" => File.join(CACHES, "huggingface"),
    "HF_HUB_OFFLINE" => "1",
    "HF_DATASETS_DISABLE_PROGRESS_BARS" => "1"
  }.freeze

  # Seconds a spec waits for any one thing before it fails, so a mistake fails the run and never hangs it.
  WAIT = 10

  # A thread whose value is waited for within a bound.
  class Bounded < Thread
    def value(seconds = WAIT)
      # Thread#raise would raise in this thread, not in its caller.
      Kernel.raise "no value within #{seconds} s" unless join(seconds)

      super()
    end
  end

  # The stand-in provider, started once for the whole run, whichever object asks for it.
  module Provider
    class << self
      def url
        @url ||= start
      end

      private

      def start
        reader, writer = IO.pipe
        script = File.join(ROOT, "python", "parity", "provider.py")
        pid = Process.spawn(DSPyRb::Setup::Environment.python, "-I", script, out: writer)

        writer.close
        owner = Process.pid

        # A forked worker runs this hook too, and must leave the provider to the specs that started it.
        at_exit { Process.kill("TERM", pid) if Process.pid == owner }

        "http://127.0.0.1:#{Support.line(reader)[/\d+/]}"
      end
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

  def provider
    Provider.url
  end

  def script(*rules)
    Net::HTTP.post(URI("#{provider}/__reset"), "{}")
    Net::HTTP.post(URI("#{provider}/__script"), JSON.generate(rules:))
  end

  def recorded
    JSON.parse(Net::HTTP.get(URI("#{provider}/__recorded")))["requests"]
  end

  def openai(**)
    DSPyRb::LM[
      "openai/gpt-4.1-mini",
      api_base: "#{provider}/v1",
      model_type: "chat",
      cache: false,
      num_retries: 0,
      **
    ]
  end

  def fresh_python(**settings)
    saved = start_python(**settings)

    yield
  ensure
    stop_python(saved)
  end

  # The specs' settings for a Python of its own, which the next call starts; gives back the settings they replace.
  def start_python(**settings)
    DSPyRb::Runtime::Registry.shutdown
    saved = DSPyRb.config.to_h.slice(:lm, :adapter, :env, :threads, :logging, :attach, :environment)

    configure(adapter: DSPyRb::Adapter.chat, env: KEYS.merge(HUGGING_FACE), **settings)
    saved
  end

  def stop_python(saved)
    DSPyRb::Runtime::Registry.shutdown(0)
    configure(**saved)
  end

  # No LM configured for the block, as an app that sets none.
  def without_lm
    saved = DSPyRb.config.lm

    DSPyRb.config.lm = nil
    yield
  ensure
    DSPyRb.config.lm = saved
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

  # What a script run on the environment's Python prints, as JSON.
  def python_json(script)
    printed, status = Open3.capture2(DSPyRb::Setup::Environment.python, "-I", "-c", script)

    raise "the script failed: #{status}" unless status.success?

    JSON.parse(printed)
  end

  # The folders the gem's structs and named types live in, each a prefix of the paths inside it.
  def value_homes
    %w[values wire].map { File.join(ROOT, "lib", "dspy_rb", _1, "") }
  end

  def configure(**settings)
    DSPyRb.configure { |config| settings.each { |name, value| config.public_send(:"#{name}=", value) } }
  end
end
