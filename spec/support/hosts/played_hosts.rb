# frozen_string_literal: true

module Support
  # The failing and completing hosts the spec plays in Ruby.
  module PlayedHosts
    RATE_LIMITED = {
      ancestry: %w[LMRateLimitError LMProviderError LMError DSPyError Exception BaseException],
      message: "rate limited",
      retryable: true
    }.freeze

    # Fails or completes by the question asked.
    def self.reply(request)
      id = request[:id]

      return Support.welcome(id) if request[:kind] == "hello"

      calls = [Support.model_call(request)]

      return { id:, kind: "failed", error: RATE_LIMITED, calls: } if request.dig(:inputs, :question) == "fail"

      { id:, kind: "completed", outputs: { answer: "ok" }, calls: }
    end

    # The failing host, played in Ruby, answering by `reply`.
    def failing_host
      @failing_host ||= Host.new(->(request) { PlayedHosts.reply(request) })
    end

    def on_failing_host(example)
      played(failing_host, example)
    end

    # The completing host, played in Ruby: Support.completing_host, one an example.
    def completing
      @completing ||= Support.completing_host
    end

    def on_completing_host(example)
      played(completing, example)
    end
  end
end
