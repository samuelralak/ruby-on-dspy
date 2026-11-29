# frozen_string_literal: true

module Support
  # The stopping and completing hosts the spec plays in Ruby, which a group's Python attaches to. Neither runs a Python
  # script: PythonHost's stopping host is python/tests/support/stopping_host.py, a real one.
  module PlayedHosts
    STOP = { python_class: "pilot.Cap", attributes: { code: 75 } }.freeze

    RATE_LIMITED = {
      ancestry: %w[LMRateLimitError LMProviderError LMError DSPyError Exception BaseException],
      message: "rate limited",
      retryable: true
    }.freeze

    # Stops, fails or completes by the question asked.
    def self.reply(request)
      id = request[:id]

      return Support.welcome(id) if request[:kind] == "hello"

      calls = [Support.model_call(request)]

      case request.dig(:inputs, :question)
      when "stop" then { id:, kind: "stopped", stop: STOP, calls: }
      when "fail" then { id:, kind: "failed", error: RATE_LIMITED, calls: }
      else { id:, kind: "completed", outputs: { answer: "ok" }, calls: }
      end
    end

    # The stopping host, played in Ruby, answering by `reply`.
    def stopping_host
      @stopping_host ||= Host.new { |request| PlayedHosts.reply(request) }
    end

    def on_stopping_host(example)
      fresh_python(attach: stopping_host.attach, lm: DSPyRb::LM.host(:task), &example)
    end

    def calls_to_host
      Support.calls_asked(stopping_host).size
    end

    # The completing host, played in Ruby: Support.completing_host, one an example.
    def completing
      @completing ||= Support.completing_host
    end

    def on_completing_host(example)
      fresh_python(attach: completing.attach, lm: DSPyRb::LM.host(:task), &example)
    end
  end
end
