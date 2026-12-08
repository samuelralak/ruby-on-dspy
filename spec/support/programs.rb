# frozen_string_literal: true

module Support
  # Programs and tools written as their authors write them.
  module Programs
    # A program with its predictor at `answer`, and a log of what its rescues and ensures saw.
    class Logged < DSPyRb::Module
      attr_reader :log

      def initialize
        super
        @answer = DSPyRb::Predict["question -> answer"]
        @log = []
      end
    end

    # A program answering with its Predict at `answer`.
    class Answering < Logged
      def forward(question:)
        @answer.call(question:)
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

    # The parts given, held at `inner`, `thought` and `plain`, each called on the question in turn.
    class Holding < DSPyRb::Module
      def initialize(inner, thought, plain)
        super()
        @inner = inner
        @thought = thought
        @plain = plain
      end

      def forward(question:)
        @inner.call(question:)
        @thought.call(question:)
        @plain.call(question:)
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

    # Querying's steps, each holding the LM given for it.
    class Routed < DSPyRb::Module
      def initialize(query_lm, answer_lm)
        super()
        @query = DSPyRb::Predict["question -> query", lm: query_lm]
        @answer = DSPyRb::ChainOfThought["question, query -> answer", lm: answer_lm]
      end

      def forward(question:)
        @answer.call(question:, query: @query.call(question:).query)
      end
    end

    # One list given to a thought and an answer, and added to after each, as DSPy's tool_use tutorial; or a copy each.
    class Looping < DSPyRb::Module
      def initialize(copied: false)
        super()
        @think = DSPyRb::Predict["question, steps -> thought"]
        @answer = DSPyRb::Predict["question, steps -> answer"]
        @copied = copied
      end

      def forward(question:, steps: [])
        steps << @think.call(question:, steps: @copied ? steps.dup : steps).thought

        @answer.call(question:, steps: @copied ? steps.dup : steps).tap { steps << _1.answer }
      end
    end

    # A ReAct over the tool given at `agent`, then the block given, once the ReAct returns.
    class Acting < DSPyRb::Module
      def initialize(tool, &after)
        super()
        @agent = DSPyRb::ReAct["question -> answer", tools: [tool], max_iters: 2]
        @after = after
      end

      def forward(question:)
        @agent.call(question:).tap { @after.call }
      end
    end

    # A signature with a key pasted into its instructions.
    class Brief < DSPyRb::Signature
      instructions "Answer in key-value pairs, with sk-live-0123456789 in mind"
      input :question
      output :answer
    end

    # A customer's latest message answered with the thread's earlier turns, as DSPy's History.
    class Conversation < DSPyRb::Signature
      input :message
      input :thread, DSPyRb::Types::History
      output :reply
    end

    # A Predict of Conversation at `reply`, given each call's thread.
    class Replying < DSPyRb::Module
      def initialize
        super
        @reply = DSPyRb::Predict[Conversation]
      end

      def forward(message:, thread:)
        @reply.call(message:, thread:)
      end
    end

    # A ticket's two outputs DSPy can decide, the first described.
    class Triage < DSPyRb::Signature
      input :ticket
      output :urgent, DSPyRb::Types::Boolean, desc: "Must a person act today?"
      output :category, DSPyRb::Types::Literal["billing", "bug"]
    end

    # A ticket's decisions declared as DSPy's page declares them, each described.
    class Decided < DSPyRb::Signature
      input :ticket
      output :urgent, DSPyRb::Types::Noul[true => "Blocked", false => "Usable"], desc: "Blocked?"
      output :severity, DSPyRb::Types::Score["Minor", "Major", "Critical"], desc: "How bad?"
      output :category, DSPyRb::Types::Choice["billing" => "Payment", "technical" => "Product bug"], desc: "Which team?"
    end

    # A photo, answered about.
    class Looking < DSPyRb::Signature
      input :photo, DSPyRb::Types::Image
      output :answer
    end

    # A Predict of Brief at `brief`, and a search service's keys its author pasted in.
    class Briefing < DSPyRb::Module
      def initialize
        super
        @brief = DSPyRb::Predict[Brief]
      end

      # The old keys, sk-live-0123456789 and AIzaSy0123456789, are revoked.
      def key_facts_from_the_search_service
        api_key = "plain0123456789"

        { api_key: }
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

    def program(&)
      Class.new(Logged, &).new
    end

    def nested_program
      Nested.new
    end

    # Nested given a demo for each predictor, and a text for its Predict, held at `first` and `again`.
    def taught_program
      demo = DSPyRb::Example[question: "What is 2+2?", answer: "4"]

      nested_program.with_demos("first" => [demo], "inner.answer.predict" => [demo])
                    .with_instructions("first" => "Answer in one word.")
    end

    # A compiled Module at `inner`, a compiled ChainOfThought at `thought` and a compiled Predict at `plain`.
    def compiled_parts
      parts = [Inner.new, DSPyRb::ChainOfThought["question -> answer"], DSPyRb::Predict["question -> answer"]]

      Holding.new(*parts.map { compiled(_1) })
    end

    # Its parts as the gem sees them, which it keeps to itself.
    def parts_of(program)
      DSPyRb.const_get(:Parts).new(program)
    end

    def compiled(program)
      parts_of(program).marked(true)
    end

    def seen_by_on_call(&)
      [].tap { |seen| DSPyRb.context(on_call: ->(call) { seen << call }, &) }
    end
  end
end
