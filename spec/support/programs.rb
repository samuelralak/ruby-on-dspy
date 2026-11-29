# frozen_string_literal: true

module Support
  # Hosts played by the spec, and programs written as their authors write them.
  module Programs
    STOP = { python_class: "pilot.Cap", attributes: { code: 75 } }.freeze

    RATE_LIMITED = {
      ancestry: %w[LMRateLimitError LMProviderError LMError DSPyError Exception BaseException],
      message: "rate limited",
      retryable: true
    }.freeze

    # A program with its predictor at `answer`, and a log of what its rescues and ensures saw.
    class Logged < DSPyRb::Module
      attr_reader :log

      def initialize
        super
        @answer = DSPyRb::Predict["question -> answer"]
        @log = []
      end
    end

    # A program holding a ChainOfThought at `answer`.
    class Inner < DSPyRb::Module
      def initialize
        super
        @answer = DSPyRb::ChainOfThought["question -> answer"]
      end

      def forward(question:)
        @answer.call(question:)
      end
    end

    # A Predict at `first`, held again at `again`, and an Inner at `inner`.
    class Nested < DSPyRb::Module
      def initialize
        super
        @first = DSPyRb::Predict["question -> answer"]
        @inner = Inner.new
        @again = @first
      end

      def forward(question:)
        @first.call(question:)
        @inner.call(question:)
      end
    end

    # A query for the question at `query`, then a ChainOfThought's answer from both at `answer`.
    class Querying < DSPyRb::Module
      def initialize
        super
        @query = DSPyRb::Predict["question -> query"]
        @answer = DSPyRb::ChainOfThought["question, query -> answer"]
      end

      def forward(question:)
        @answer.call(question:, query: @query.call(question:).query)
      end
    end

    # Answers with the question, making no model call.
    class Echoing < DSPyRb::Module
      def forward(question:)
        DSPyRb::Prediction[answer: question]
      end
    end

    # A tool with a typed argument, an optional one with a description, and one of no type.
    class SearchDocs < DSPyRb::Tool
      desc "Search the docs.\n\n    Use it before answering."
      arg :query, String
      arg :limit, Integer, default: 5, desc: "how many passages"
      arg :raw

      def call(query:, limit:, raw:)
        { query:, limit:, raw: }
      end
    end

    # The tool the calling-back host asks for, answering with its argument's default.
    class Lookup < DSPyRb::Tool
      arg :key, String, default: "Paris"

      def call(key:)
        key
      end
    end

    # The weather at its key, under the calling-back host's tool name.
    class Weather < Lookup
      tool_name "lookup"

      def call(key:)
        "Sunny in #{key}"
      end
    end

    # A lookup that asks a predictor of its own, then raises.
    class Failing < Lookup
      tool_name "lookup"

      def call(key:)
        DSPyRb::Predict["key -> found"].call(key:) && raise("no such key")
      end
    end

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

    def stopping_host
      @stopping_host ||= Host.new { |request| Programs.reply(request) }
    end

    def on_stopping_host(example)
      fresh_python(attach: stopping_host.attach, lm: DSPyRb::LM.host(:task), &example)
    end

    def completing
      @completing ||= Support.completing_host
    end

    def on_completing_host(example)
      fresh_python(attach: completing.attach, lm: DSPyRb::LM.host(:task), &example)
    end

    def program(&)
      Class.new(Logged, &).new
    end

    def nested_program
      Nested.new
    end

    def calls_to_host
      Support.calls_asked(stopping_host).size
    end

    def seen_by_on_call(&)
      [].tap { |seen| DSPyRb.context(on_call: ->(call) { seen << call }, &) }
    end
  end
end
