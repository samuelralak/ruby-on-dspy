# frozen_string_literal: true

require "net/http"

# The stand-in provider every spec that calls a model sends its requests to.
module Support
  # The stand-in provider, started once for the whole run, whichever object asks for it.
  module Provider
    class << self
      def url
        @url ||= start
      end

      private

      def start
        reader, writer = IO.pipe
        script = File.join(ROOT, "python", "tests", "support", "provider.py")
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

  # TypeSafe's Jev, at the stand-in.
  def jev
    DSPyRb::LM["typesafe:jev-latest", api_base: provider, cache: false, num_retries: 0]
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
end
