# frozen_string_literal: true

module Parity
  # Ruby's side of the cases, written as a user writes it; reference.py writes the same programs in Python.
  module Programs
    PASSAGES = {
      "tides" => ["The Moon's pull raises the sea.", "Most coasts see two tides a day."],
      "nothing" => []
    }.freeze

    # Fields in an order of their own.
    class Order < DSPyRb::Signature
      input :topic
      input :audience
      output :title
      output :summary
    end

    # A description on some fields only.
    class Described < DSPyRb::Signature
      input :ticket, desc: "The customer's own words."
      output :category
      output :urgency, desc: "low, medium or high"
    end

    # Every type a field may name.
    class Typed < DSPyRb::Signature
      input :text, String
      input :count, Integer
      input :ratio, Float
      input :urgent, DSPyRb::Types::Boolean
      input :tags, DSPyRb::Types::List[String]
      input :scores, DSPyRb::Types::Dict[String, Integer]
      input :note, DSPyRb::Types::Optional[String]
      output :label, DSPyRb::Types::Literal["billing", "bug", "other"]
      output :confidence, Float
    end

    # Instructions given in the signature.
    class Given < DSPyRb::Signature
      instructions "Answer in one word."
      input :question
      output :answer
    end

    # The value table's fields.
    class Values < DSPyRb::Signature
      input :text, String
      input :empty, String
      input :count, Integer
      input :big, Integer
      input :ratio, Float
      input :tiny, Float
      input :flag, DSPyRb::Types::Boolean
      input :off, DSPyRb::Types::Boolean
      input :missing, DSPyRb::Types::Optional[String]
      input :items, DSPyRb::Types::List[String]
      input :nested, DSPyRb::Types::Dict[String, DSPyRb::Types::List[Integer]]
      output :echo
    end

    # One decision, which ReAnchor fits.
    class Urgency < DSPyRb::Signature
      input :ticket
      output :urgent, DSPyRb::Types::Boolean, desc: "Must a person act today?"
    end

    # A search query for a question.
    class Query < DSPyRb::Signature
      input :question
      output :query
    end

    # An answer from passages.
    class Answer < DSPyRb::Signature
      input :question
      input :passages, DSPyRb::Types::List[String]
      output :answer
    end

    # A question and its context, for demos.
    class QA < DSPyRb::Signature
      input :question
      input :context, DSPyRb::Types::List[String]
      output :answer
    end

    # Demos complete, with extra fields, with dspy_ fields and missing one, and with an empty list.
    DEMOS = [
      DSPyRb::Example[question: "Capital of Italy?", context: ["Rome is Italy's capital."], answer: "Rome"]
        .with_inputs(:question, :context),
      DSPyRb::Example[
        question: "Capital of Spain?",
        context: ["Madrid."],
        answer: "Madrid",
        reasoning: "Spain's capital is Madrid.",
        augmented: true
      ],
      DSPyRb::Example[question: "Capital of Peru?", answer: "Lima", dspy_uuid: "u-1", dspy_split: "train"],
      DSPyRb::Example[question: "Capital of Chile?", context: [], answer: "Santiago"]
    ].freeze

    # A photo, a clip that may be missing, and papers.
    class Viewed < DSPyRb::Signature
      input :photo, DSPyRb::Types::Image
      input :clip, DSPyRb::Types::Optional[DSPyRb::Types::Audio]
      input :papers, DSPyRb::Types::List[DSPyRb::Types::File]
      output :answer
    end

    # A Predict at `view`, given the media a run's name makes as its call comes.
    class Viewing < DSPyRb::Module
      def initialize(views)
        super()
        @views = views
        @view = DSPyRb::Predict[Viewed]
      end

      def forward(run:)
        @view.call(**@views.fetch(run).call)
      end
    end

    # One predictor, at `answer`.
    class Single < DSPyRb::Module
      def initialize
        super
        @answer = DSPyRb::Predict["question -> answer"]
      end

      def forward(question:)
        @answer.call(question:)
      end
    end

    # Both kinds: a Predict at `answer`, a ChainOfThought at `reason`.
    class Both < DSPyRb::Module
      def initialize
        super
        @answer = DSPyRb::Predict["question -> answer"]
        @reason = DSPyRb::ChainOfThought["question -> answer"]
      end

      def forward(question:)
        @answer.call(question:)
        @reason.call(question:)
      end
    end

    # Urgency at `triage`, opted in by its criteria, which ReAnchor keeps as it fits the threshold.
    class Desk < DSPyRb::Module
      def initialize
        super
        @triage = DSPyRb::Predict[Urgency].with_criteria(:urgent, { "true" => "Nobody can use the site." })
      end

      def forward(ticket:)
        @triage.call(ticket:)
      end
    end

    # A query, a retrieval in forward, then an answer from what came back.
    class TwoStep < DSPyRb::Module
      def initialize
        super
        @generate_query = DSPyRb::Predict[Query]
        @answer = DSPyRb::ChainOfThought[Answer]
      end

      def forward(question:)
        query = @generate_query.call(question:).query

        @answer.call(question:, passages: PASSAGES.fetch(query, []))
      end
    end

    # TwoStep, its query step holding the LM given as its own.
    class Owned < TwoStep
      def initialize(lm)
        super()
        @generate_query = DSPyRb::Predict[Query, lm:]
      end
    end

    # A ChainOfThought's reasoning passed on in steps, added to after the answer, as DSPy's tool_use; no answer raises.
    class Stepped < DSPyRb::Module
      def initialize
        super
        @think = DSPyRb::ChainOfThought["question -> answer"]
        @answer = DSPyRb::Predict["question, steps -> answer"]
      end

      def forward(question:)
        thought = @think.call(question:)
        steps = [{ reasoning: thought.reasoning }]
        answered = @answer.call(question:, steps:)

        steps << { answer: answered.answer }
        raise "No answer" if answered.answer == "No idea"

        DSPyRb::Prediction[**answered.to_h, reasoning: thought.reasoning, steps:]
      end
    end

    # Sixteen questions, half of them France's, as an evaluate's devset.
    CAPITALS = 16.times.map do |n|
      DSPyRb::Example[question: "Capital number #{n}?", answer: n.even? ? "Paris" : "Rome"].with_inputs(:question)
    end.freeze

    # Questions answered by a response, the fields DSPy's SemanticF1 reads.
    RESPONSES = 2.times.map do |n|
      DSPyRb::Example[question: "Capital number #{n}?", response: n.even? ? "Paris" : "Rome"].with_inputs(:question)
    end.freeze

    # Labeled rows for demos: a question, its query, the passages that came back, and the answer.
    LABELED = [
      ["What pulls the sea?", "tides", ["The Moon's pull raises the sea."], "The Moon"],
      ["How often does the sea rise?", "tides", ["Most coasts see two tides a day."], "Twice a day"],
      ["What lights the day?", "sun", ["The Sun lights the day."], "The Sun"],
      ["What is the sky made of?", "air", [], "Unknown"]
    ].map do |question, query, passages, answer|
      DSPyRb::Example[question:, query:, passages:, answer:].with_inputs(:question)
    end.freeze

    # LABELED with a ChainOfThought's reasoning and a ReAct's history among each row's labels, as predictions give them.
    TAUGHT = LABELED.map do |row|
      history = DSPyRb::Values::History[messages: [{ "question" => row[:question], "answer" => row[:answer] }]]

      row.copy(reasoning: DSPyRb::Values::Reasoning.new("Because #{row[:answer]}."), history:)
    end.freeze

    # A judge a Ruby metric calls.
    JUDGE = DSPyRb::Predict["question, answer -> verdict"]

    # Five tools with every kind of argument among them: typed ones, defaults, untyped ones, and none.
    class GetWeather < DSPyRb::Tool
      desc "Get the current weather for a city."
      arg :city, String

      def call(city:)
        city == "Nowhere" ? raise(ArgumentError, "no such city") : "Sunny in #{city}"
      end
    end

    # Passages as many as its limit, with what it searched by.
    class SearchDocs < DSPyRb::Tool
      desc "Search the docs; returns the top passages, as many as the limit."
      arg :query, String
      arg :limit, Integer, default: 3
      arg :tags, DSPyRb::Types::List[String], default: []
      arg :boost, Float, default: 1.5
      arg :weights, DSPyRb::Types::Dict[String, Integer], default: {}

      def call(query:, limit:, tags:, boost:, weights:)
        { passages: Array.new(limit) { |n| "#{query} #{n}" }, tags:, boost:, weights: }
      end
    end

    # A Hash.
    class BookRoom < DSPyRb::Tool
      desc "Book a hotel room.\n\n    Use it once the guest has confirmed."
      arg :name, String
      arg :nights, Integer
      arg :smoking, DSPyRb::Types::Boolean, default: false
      arg :note, DSPyRb::Types::Optional[String], default: nil
      arg :kind, DSPyRb::Types::Literal["single", "double"], default: "single"

      def call(name:, nights:, smoking:, note:, kind:)
        { booked: name, nights:, smoking:, note:, kind: }
      end
    end

    # No arguments.
    class WhatTime < DSPyRb::Tool
      desc "Tell the time now."

      def call
        "noon"
      end
    end

    # No types.
    class Untyped < DSPyRb::Tool
      desc "Echo what it is given."
      arg :first
      arg :second, default: 2

      def call(first:, second:)
        [first, second]
      end
    end

    FIVE = [GetWeather, SearchDocs, BookRoom, WhatTime, Untyped].freeze

    # Tools returning a list, a Hash and a number.
    class Passages < DSPyRb::Tool
      desc "Give the passages."

      def call
        PASSAGES.fetch("tides")
      end
    end

    # A Hash.
    class Facts < DSPyRb::Tool
      desc "Give the facts."

      def call
        { tides: 2, cause: "the Moon" }
      end
    end

    # A number.
    class Count < DSPyRb::Tool
      desc "Count the tides."

      def call
        2
      end
    end

    # A tool that asks a predictor of its own.
    class AskExpert < DSPyRb::Tool
      EXPERT = DSPyRb::Predict["topic -> briefing"]

      desc "Ask an expert about a topic."
      arg :topic, String

      def call(topic:)
        EXPERT.call(topic:).briefing
      end
    end

    # A tool giving a Prediction.
    class LookUp < DSPyRb::Tool
      desc "Look a query up."
      arg :query, String

      def call(query:)
        DSPyRb::Prediction[found: query, sources: 2]
      end
    end

    # A ReAct given a photo made as its call comes, with a shelf to look at; its history then given on, if asked.
    class Shelving < DSPyRb::Module
      # Pictures of the shelf: one by its URL, one from a file.
      class Shelf < DSPyRb::Tool
        desc "Look at the shelf."

        def call
          [DSPyRb::Image["https://example.com/shelf.png"], DSPyRb::Image.from_path(Cases.media("photo.png"))]
        end
      end

      # The shelf's picture and a note on it, in a Prediction.
      class Noted < Shelf
        tool_name "shelf"

        def call
          DSPyRb::Prediction[pic: DSPyRb::Image.from_path(Cases.media("photo.png")), note: "a shelf"]
        end
      end

      # A ReAct's turn after its history: each field its messages hold, the history too.
      class Followed < DSPyRb::Signature
        input :photo, DSPyRb::Types::Image
        input :history, DSPyRb::Types::History
        input :turn_budget
        output :next_thought
        output :answer
      end

      def initialize(shelf = Shelf.new, follow: false)
        super()
        @agent = DSPyRb::ReAct[Support::Programs::Looking, tools: [shelf], max_iters: 3]
        @follow = DSPyRb::Predict[Followed] if follow
      end

      def forward(**)
        photo = DSPyRb::Image.from_path(Cases.media("photo.png"))
        result = @agent.call(photo:)

        @follow ? @follow.call(photo:, history: result.history, turn_budget: "Turn 9.") : result
      end
    end

    # Twenty rows in Python's orders: random.Random's shuffle and sample, and DSPy's train_test_split, by seed 0.
    class Drawn < DSPyRb::Module
      ROWS = (0...20).to_a.freeze

      def forward
        random = DSPyRb::PythonRandom[0]
        split = DSPyRb::DataLoader.train_test_split(ROWS, train_size: 0.75, random_state: 0)

        DSPyRb::Prediction[shuffled: random.shuffle(ROWS), sampled: random.sample(ROWS, 5), **split]
      end
    end

    # A CSV file as DSPy's DataLoader reads it: each row's fields and input keys.
    class FromCsv < DSPyRb::Module
      def forward(path:)
        rows = DSPyRb::DataLoader.from_csv(path, input_keys: [:ticket])

        DSPyRb::Prediction[rows: rows.map(&:to_h), inputs: rows.map { _1.inputs.keys }]
      end
    end

    # Instructions cleandoc reshapes, as a Python class's docstring holds them.
    class Reshaped < DSPyRb::Signature
      instructions "Answer from the weather.\n    - be brief\n    - say when it is unknown"
      input :question
      output :answer
    end

    # The program it holds, at `program`, called under a copy of the LM in force, as a retry for another answer is.
    class Rollout < DSPyRb::Module
      def initialize(program, **changes)
        super()
        @program = program
        @changes = { rollout_id: 1, temperature: 1.0, **changes }
      end

      def forward(**inputs)
        DSPyRb.context(lm: DSPyRb.lm.copy(**@changes)) { @program.call(**inputs) }
      end
    end

    # A ReAct at `agent`.
    class Agent < DSPyRb::Module
      def initialize
        super
        @agent = DSPyRb::ReAct["question -> answer", tools: [GetWeather.new], max_iters: 3]
      end

      def forward(question:)
        @agent.call(question:)
      end
    end

    # A ReAct over the tools given, by their classes, with three turns at most unless said.
    def self.react(*tools, max_iters: 3, signature: "question -> answer")
      DSPyRb::ReAct[signature, tools: tools.map(&:new), max_iters:]
    end

    # A metric that waits a moment for company, so the most calls in flight at once show how many workers DSPy ran.
    class Peak
      extend Dry::Initializer

      # One more than the fewest workers a case runs, and how long a call waits for it.
      CROWD = 5
      WAIT = 0.3

      option :lock, default: proc { Mutex.new }, reader: :private
      option :arrived, default: proc { ConditionVariable.new }, reader: :private
      option :present, default: proc { 0 }, reader: :private
      option :most, default: proc { 0 }

      def call(example, prediction)
        lock.synchronize do
          # Counted as each call comes and goes, under the lock.
          @present += 1
          @most = [most, present].max

          arrived.broadcast
          wait
          @present -= 1
        end

        example[:answer] == prediction.answer
      end

      private

      def wait
        ends = now + WAIT

        arrived.wait(lock, ends - now) while present < CROWD && now < ends
      end

      def now
        ::Process.clock_gettime(::Process::CLOCK_MONOTONIC)
      end
    end

    # DSPy's lm(prompt, **options) of the LM in force, called directly: its outputs, and each call's cost DSPy holds.
    class Generating
      extend Dry::Initializer

      option :options, default: proc { {} }, reader: :private

      def call(prompt:)
        costs = []
        outputs = DSPyRb.context(on_call: ->(call) { costs << call.cost }) { DSPyRb.config.lm.call(prompt, **options) }

        DSPyRb::Prediction[outputs:, costs:]
      end
    end

    # A predictor's answer, and the details of each of its calls' cost, as DSPy gives them.
    class Priced < DSPyRb::Module
      def initialize
        super
        @answer = DSPyRb::Predict["question -> answer"]
      end

      def forward(question:)
        details = []
        answer = DSPyRb.context(on_call: ->(call) { details << call.cost_details }) { @answer.call(question:).answer }

        DSPyRb::Prediction[answer:, details:]
      end
    end

    # An outline of the answer from the LM it holds, called directly, then the answer of a predictor at `answer`.
    class Outlined < DSPyRb::Module
      def initialize(lm)
        super()
        @lm = lm
        @answer = DSPyRb::Predict["question -> answer"]
      end

      def forward(question:)
        outline = @lm.call("Outline an answer to: #{question}").first

        @answer.call(question: "#{question} #{outline}")
      end
    end

    # DSPy's compile of a program on LABELED, then a call of what it gave: outputs, texts, demos, fields, mark, results.
    class Compiled
      extend Dry::Initializer

      param :program
      param :optimizer, reader: :private
      option :compiling, default: proc { {} }, reader: :private
      option :trainset, default: proc { LABELED }, reader: :private

      def call(**inputs)
        compiled = optimizer.compile(program, trainset:, **compiling)
        results = { results: compiled.detailed_results, report: }.compact

        DSPyRb::Prediction[**compiled.call(**inputs).to_h, **read(compiled), compiled: compiled.compiled?, **results]
      end

      private

      def read(compiled)
        {
          instructions: compiled.instructions,
          demos: compiled.demos.transform_values { _1.map(&:to_h) },
          fields: compiled.fields
        }
      end

      # ReAnchor's report, which DSPy keeps on the optimizer, not the program.
      def report
        optimizer.report if optimizer.respond_to?(:report)
      end
    end

    # 1.0 for the right answer, else 0.0; asked about one predictor, with feedback naming it and its step count.
    def self.feedback(example, prediction, _trace = nil, pred_name = nil, pred_trace = nil)
      score = example[:answer] == prediction.answer ? 1.0 : 0.0

      pred_name ? DSPyRb::Prediction[score:, feedback: "#{pred_name}, #{pred_trace.size}: #{example[:answer]}."] : score
    end

    # A program loaded from a file DSPy saved, then called: its outputs, the file's text, and its mark.
    class Saved
      extend Dry::Initializer

      param :program
      param :text, reader: :private

      def call(**inputs)
        DSPyRb::Prediction[**program.call(**inputs).to_h, saved: text, compiled: program.compiled?]
      end
    end

    # A ReAct over a photo bootstrapped with SEEN on the photo, saved, then loaded into the ReAct and called on it.
    class Stored
      extend Dry::Initializer

      param :program, default: proc { DSPyRb::ReAct[Support::Programs::Looking, tools: [Shelving::Shelf.new]] }

      def call(**)
        photo = DSPyRb::Image.from_path(Cases.media("photo.png"))
        trainset = [DSPyRb::Example[photo:, answer: "A mug."].with_inputs(:photo)]
        compiled = DSPyRb::BootstrapFewShot[metric: Cases::SEEN, max_labeled_demos: 0].compile(program, trainset:)

        Dir.mktmpdir do |folder|
          path = File.join(folder, "stored.json")

          compiled.save(path)
          DSPyRb::Prediction[**program.load(path).call(photo:).to_h, saved: File.read(path)]
        end
      end
    end

    # TwoStep compiled on LABELED and given a text, saved, then loaded into a TwoStep of its own.
    def self.saved
      compiled = DSPyRb::LabeledFewShot[k: 2].compile(TwoStep.new, trainset: LABELED)

      Dir.mktmpdir do |folder|
        path = File.join(folder, "two_step.json")

        compiled.with_instructions("generate_query" => "Write a search query.\n").save(path)
        Saved.new(TwoStep.new.load(path), File.read(path))
      end
    end

    # DSPy's Evaluate as outputs: the score, each row's outputs and score, the calls, and the peak or rows if asked.
    class Evaluated
      extend Dry::Initializer

      param :program
      param :evaluate, reader: :private
      option :overrides, default: proc { {} }, reader: :private
      option :peak, optional: true, reader: :private

      def call(**)
        result = evaluate.call(program, **overrides)
        rows = result.results.map { |_, prediction, score| [prediction.to_h, row(score)] }

        DSPyRb::Prediction[score: result.score, rows:, calls: result.spend.calls.size, **extras]
      end

      private

      def row(score)
        score.is_a?(DSPyRb::Prediction) ? score.to_h : score
      end

      def extras
        saved = overrides[:save_as_json]

        { peak: peak&.most, saved: saved && JSON.parse(File.read(saved)).tap { File.delete(saved) } }.compact
      end
    end

    # A ChainOfThought evaluated with a Peak over CAPITALS, made with 8 workers and called with 4, saving its rows.
    def self.overridden
      peak = Peak.new
      saved = File.join(Dir.tmpdir, "ruby-on-dspy-parity-#{Process.pid}.json")
      evaluate = DSPyRb::Evaluate[devset: CAPITALS, metric: peak, num_threads: 8]

      overrides = { num_threads: 4, save_as_json: saved }

      Evaluated.new(DSPyRb::ChainOfThought["question -> answer"], evaluate, overrides:, peak:)
    end
  end
end
