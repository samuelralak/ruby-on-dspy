# frozen_string_literal: true

RSpec.describe DSPyRb::Module do
  describe "a host's stop" do
    let(:host) { Support::Host.new { |request| host_reply(request) } }

    around { |example| fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task), &example) }

    def host_reply(request)
      id = request[:id]

      return Support.welcome(id) if request[:kind] == "hello"

      calls = [model_call(request[:component])]

      case request.dig(:inputs, :question)
      when "stop" then { id:, kind: "stopped", stop: { python_class: "pilot.Cap", attributes: { code: 75 } }, calls: }
      when "fail" then { id:, kind: "failed", error: rate_limited, calls: }
      else { id:, kind: "completed", outputs: { answer: "ok" }, calls: }
      end
    end

    def model_call(component)
      {
        component:,
        instruction: "Answer.",
        model: "task",
        messages: [],
        settings: {},
        cache_hit: false,
        duration_ms: 1,
        outcome: "completed"
      }.compact
    end

    def rate_limited
      {
        ancestry: %w[LMRateLimitError LMProviderError LMError DSPyError Exception BaseException],
        message: "rate limited",
        retryable: true
      }
    end

    # A program as its author writes it: its predictor at `answer`, and what its rescues and ensures saw.
    let(:program_class) do
      Class.new(described_class) do
        attr_reader :log

        def initialize
          super
          @answer = DSPyRb::Predict["question -> answer"]
          @log = []
        end
      end
    end

    def program(&) = Class.new(program_class, &).new

    def calls_to_host = host.requests.size.times.map { host.requests.pop }.count { _1[:kind] == "call" }

    it "is not swallowed by a rescue, and carries the host's class, attributes and calls" do
      stopped = program do
        def forward(question:)
          @answer.call(question:)
        rescue StandardError => e
          log << e
          DSPyRb::Prediction[answer: "swallowed"]
        end
      end

      expect { stopped.call(question: "stop") }.to raise_error(DSPyRb::Stopped) do |error|
        expect([error.python_class, error.attributes]).to eq(["pilot.Cap", { code: 75 }])
        expect(error.calls.map(&:component)).to eq(["answer"])
      end

      expect(stopped.log).to eq([])
    end

    it "runs every ensure on its way out" do
      stopped = program do
        def forward(question:)
          @answer.call(question:)
        rescue StandardError
          log << :rescued
          DSPyRb::Prediction[answer: "swallowed"]
        ensure
          log << :ensured
        end
      end

      expect { stopped.call(question: "stop") }.to raise_error(DSPyRb::Stopped)
      expect(stopped.log).to eq([:ensured])
    end

    it "unwinds nested programs to the outermost call, which raises it once" do
      inner = program do
        def forward(question:)
          @answer.call(question:)
        rescue StandardError
          log << :inner_rescued
          raise
        end
      end

      outer = program do
        def forward(question:)
          @inner.call(question:)
        rescue StandardError
          log << :outer_rescued
          DSPyRb::Prediction[answer: "swallowed"]
        end
      end

      outer.instance_variable_set(:@inner, inner)

      expect { outer.call(question: "stop") }.to raise_error(DSPyRb::Stopped)
      expect(inner.log + outer.log).to eq([])
    end

    it "is kept when met on another thread, and no later call reaches the host" do
      stopped = program do
        def forward(question:)
          Thread.new do
            @answer.call(question:)
          rescue DSPyRb::Stopped
            log << :thread_rescued
          end.join

          @answer.call(question: "after")
        end
      end

      expect { stopped.call(question: "stop") }.to raise_error(DSPyRb::Stopped)
      expect(stopped.log).to eq([:thread_rescued])
      expect(calls_to_host).to eq(1)
    end

    it "is raised directly by a predictor called on its own" do
      expect { DSPyRb::Predict["question -> answer"].call(question: "stop") }.to raise_error(DSPyRb::Stopped)
    end

    it "leaves other failures to raise and be rescued as ever" do
      rescued = program do
        def forward(question:)
          @answer.call(question:)
        rescue DSPyRb::LMRateLimitError => e
          log << e.class
          DSPyRb::Prediction[answer: "retried later"]
        end
      end

      expect(rescued.call(question: "fail").answer).to eq("retried later")
      expect(rescued.log).to eq([DSPyRb::LMRateLimitError])
      expect { DSPyRb::Predict["question -> answer"].call(question: "fail") }.to raise_error(DSPyRb::LMRateLimitError)
    end
  end

  describe "its predictors" do
    let(:host) { Support.completing_host }

    let(:inner_class) do
      Class.new(described_class) do
        def initialize
          super
          @answer = DSPyRb::ChainOfThought["question -> answer"]
        end

        def forward(question:) = @answer.call(question:)
      end
    end

    let(:program) do
      inner = inner_class.new

      Class.new(described_class) do
        define_method(:initialize) do
          super()
          @first = DSPyRb::Predict["question -> answer"]
          @inner = inner
          @again = @first
        end

        def forward(question:)
          @first.call(question:)
          @inner.call(question:)
        end
      end.new
    end

    around { |example| fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task), &example) }

    def program_with(&forward)
      Class.new(described_class) do
        def initialize
          super
          @answer = DSPyRb::Predict["question -> answer"]
        end

        define_method(:forward, &forward)
      end.new
    end

    it "names them as DSPy does: depth first, a ChainOfThought by its leaf, the first name held winning" do
      expect(program.named_predictors.map(&:first)).to eq(%w[first inner.answer.predict])
    end

    it "reads back DSPy's default for one given no text" do
      expect(program.instructions).to eq(
        "first" => "Described by the host.",
        "inner.answer.predict" => "Described by the host."
      )
    end

    it "copies itself with new texts, leaving the program as it was" do
      copy = program.with_instructions("first" => "A.", "inner.answer.predict" => "B.")

      expect(copy.instructions).to eq("first" => "A.", "inner.answer.predict" => "B.")
      expect(program.named_predictors.map { _2.instructions }).to eq([nil, nil])
    end

    it "refuses a text for a predictor it does not hold" do
      expect { program.with_instructions("nope" => "A.") }.to raise_error(ArgumentError, /has no predictor named nope/)
    end

    it "gives every model call made under it, in order, each under its predictor's name" do
      expect(program.call(question: "?").calls.map(&:component)).to eq(%w[first inner.answer.predict])
      expect(Support.calls_asked(host).map { _1[:component] }).to eq(%w[first inner.answer.predict])
    end

    it "refuses predictors held inside an Array or a Hash, which DSPy would name hops[0]" do
      held = Class.new(described_class) do
        def initialize
          super
          @hops = [DSPyRb::Predict["question -> answer"]]
        end
      end.new

      expect { held.named_predictors }.to raise_error(DSPyRb::Error, /@hops holds predictors inside it/)
    end

    it "refuses a forward that gives anything but a Prediction" do
      expect { program_with { |question:| question }.call(question: "?") }
        .to raise_error(TypeError, /forward returned a String, not a DSPyRb::Prediction/)
    end

    it "refuses a predictor called in forward that it does not hold" do
      loose = program_with { |question:| DSPyRb::Predict["question -> answer"].call(question:) }

      expect { loose.call(question: "?") }.to raise_error(DSPyRb::Error, /is not one of its predictors/)
    end
  end
end
