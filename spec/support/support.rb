# frozen_string_literal: true

require "net/http"

# What the specs share.
module Support
  ROOT = File.expand_path("../..", __dir__)
  ENVIRONMENT = ENV.fetch("DSPY_RB_ENVIRONMENT", File.join(ROOT, "tmp", "environment"))
  KEYS = {
    "OPENAI_API_KEY" => "spec-openai-key",
    "ANTHROPIC_API_KEY" => "spec-anthropic-key",
    "GEMINI_API_KEY" => "spec-gemini-key"
  }.freeze

  module_function

  # The example reads the error, so the thread does not report it.
  def quietly(&work)
    Thread.new do
      Thread.current.report_on_exception = false
      work.call
    end
  end

  def provider
    @provider ||= begin
      reader, writer = IO.pipe
      script = File.join(ROOT, "python", "parity", "provider.py")
      pid = Process.spawn(DSPyRb::Setup::Environment.python, "-I", script, out: writer)

      writer.close

      at_exit { Process.kill("TERM", pid) }

      "http://127.0.0.1:#{reader.gets[/\d+/]}"
    end
  end

  def script(*rules)
    Net::HTTP.post(URI("#{provider}/__reset"), "{}")
    Net::HTTP.post(URI("#{provider}/__script"), JSON.generate(rules:))
  end

  def recorded = JSON.parse(Net::HTTP.get(URI("#{provider}/__recorded")))["requests"]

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
    DSPyRb::Runtime::Registry.shutdown
    saved = DSPyRb.config.to_h.slice(:lm, :adapter, :env, :threads, :attach, :environment)

    configure(adapter: DSPyRb::Adapter.chat, env: KEYS, **settings)
    yield
  ensure
    DSPyRb::Runtime::Registry.shutdown(0)
    configure(**saved)
  end

  def configure(**settings)
    DSPyRb.configure { |config| settings.each { |name, value| config.public_send(:"#{name}=", value) } }
  end
end
