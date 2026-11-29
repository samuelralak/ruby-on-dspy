# frozen_string_literal: true

RSpec.describe DSPyRb::Module, "naming its predictors" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  it "names them as DSPy does: depth first, a ChainOfThought by its leaf, the first name held winning" do
    expect(nested_program.named_predictors.map(&:first)).to eq(%w[first inner.answer.predict])
  end

  it "gives every model call made under it, in order, each under its predictor's name" do
    expect(nested_program.call(question: "?").spend.calls.map(&:component)).to eq(%w[first inner.answer.predict])
    expect(Support.calls_asked(completing).map { _1[:component] }).to eq(%w[first inner.answer.predict])
  end

  it "refuses predictors held inside an Array or a Hash, which DSPy would name hops[0]" do
    held = program { define_method(:initialize) { super().tap { @hops = [DSPyRb::Predict["question -> answer"]] } } }

    expect { held.named_predictors }.to raise_error(DSPyRb::Error, /@hops holds predictors inside it/)
  end

  it "refuses one held as a Hash's value, too" do
    held = program do
      def initialize
        super
        @hops = { first: DSPyRb::Predict["question -> answer"] }
      end
    end

    expect { held.named_predictors }.to raise_error(DSPyRb::Error, /@hops holds predictors inside it/)
  end
end

RSpec.describe DSPyRb::Module, "its instructions" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  it "reads back DSPy's default for one given no text" do
    expect(nested_program.instructions).to eq(
      "first" => "Described by the host.",
      "inner.answer.predict" => "Described by the host."
    )
  end

  it "copies itself with new texts, leaving the program as it was" do
    program = nested_program
    copy = program.with_instructions("first" => "A.", "inner.answer.predict" => "B.")

    expect(copy.instructions).to eq("first" => "A.", "inner.answer.predict" => "B.")
    expect(program.named_predictors.map { _2.given_instruction }).to eq([nil, nil])
  end

  it "refuses a text for a predictor it does not hold, or texts not given by name" do
    expect { nested_program.with_instructions("nope" => "A.") }
      .to raise_error(DSPyRb::Error, "Support::Programs::Nested has no predictor named nope")

    expect { nested_program.with_instructions(5) }
      .to raise_error(DSPyRb::Error, /takes its predictors' texts and demos by name, as a Hash, not an Integer\z/)
  end
end

RSpec.describe DSPyRb::Module, "its forward" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  it "refuses a forward that gives anything but a Prediction" do
    bare = program do
      def forward(question:)
        question
      end
    end

    expect { bare.call(question: "?") }
      .to raise_error(DSPyRb::Error, "an unnamed module's forward returned a String, not a DSPyRb::Prediction")
  end

  it "refuses to be called with no forward of its own, or copied for no predictor, naming an unnamed class plainly" do
    expect { program.call(question: "?") }.to raise_error(DSPyRb::Error, "an unnamed module defines no forward")

    expect { program.with_instructions("nope" => "A.") }
      .to raise_error(DSPyRb::Error, "an unnamed module has no predictor named nope")
  end

  it "refuses a predictor called in forward that it does not hold" do
    loose = program do
      def forward(question:)
        DSPyRb::Predict["question -> answer"].call(question:)
      end
    end

    expect { loose.call(question: "?") }.to raise_error(DSPyRb::Error, /is not one of its predictors/)
  end
end

RSpec.describe DSPyRb::Module, "its demos" do
  include Support::Programs

  let(:demo) { DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question) }

  it "gives each predictor's demos by its name" do
    expect(nested_program.demos).to eq("first" => [], "inner.answer.predict" => [])
  end

  it "copies itself with demos by name, leaving the program as it was" do
    program = nested_program
    copy = program.with_demos("inner.answer.predict" => [demo])

    expect(copy.demos).to eq("first" => [], "inner.answer.predict" => [demo])
    expect(program.demos.values).to eq([[], []])
  end

  it "refuses demos for a predictor it does not hold" do
    expect { nested_program.with_demos("nope" => [demo]) }
      .to raise_error(DSPyRb::Error, "Support::Programs::Nested has no predictor named nope")
  end
end

RSpec.describe DSPyRb::Module, "met by a host's stop" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_stopping_host(example) }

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
      expect([error.python_class, error.attributes, error.spend.calls.map(&:component)])
        .to eq(["pilot.Cap", { code: 75 }, ["answer"]])
    end

    expect(stopped.log).to eq([])
  end
end

RSpec.describe DSPyRb::Module, "unwound by a host's stop" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_stopping_host(example) }

  it "runs every ensure on its way out" do
    stopped = program do
      def forward(question:)
        @answer.call(question:)
      rescue StandardError
        log << :rescued
      ensure
        log << :ensured
      end
    end

    expect { stopped.call(question: "stop") }.to raise_error(DSPyRb::Stopped)
    expect(stopped.log).to eq([:ensured])
  end
end

RSpec.describe DSPyRb::Module, "nested, under a host's stop" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_stopping_host(example) }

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
      end
    end

    outer.instance_variable_set(:@inner, inner)

    expect { outer.call(question: "stop") }.to raise_error(DSPyRb::Stopped)
    expect(inner.log + outer.log).to eq([])
  end
end

RSpec.describe DSPyRb::Module, "stopped on another thread" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_stopping_host(example) }

  it "keeps the stop, and no later call reaches the host" do
    stopped = program do
      def forward(question:)
        Thread.new do
          @answer.call(question:)
        rescue DSPyRb::Stopped
          log << :thread_rescued
        end.join(Support::WAIT)

        @answer.call(question: "after")
      end
    end

    expect { stopped.call(question: "stop") }.to raise_error(DSPyRb::Stopped)
    expect([stopped.log, calls_to_host]).to eq([[:thread_rescued], 1])
  end
end

RSpec.describe DSPyRb::Module, "beside other failures" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_stopping_host(example) }

  it "leaves a stop met by a predictor called on its own to raise directly" do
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

    expect([rescued.call(question: "fail").answer, rescued.log]).to eq(["retried later", [DSPyRb::LMRateLimitError]])
    expect { DSPyRb::Predict["question -> answer"].call(question: "fail") }.to raise_error(DSPyRb::LMRateLimitError)
  end
end

RSpec.describe DSPyRb::Module, "keeping the spend of a call that failed" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_stopping_host(example) }

  it "gives a failed call's model calls to on_call and to the program's calls" do
    rescued = program do
      def forward(question:)
        @answer.call(question:)
      rescue DSPyRb::LMRateLimitError
        DSPyRb::Prediction[answer: "later"]
      end
    end

    calls = nil
    seen = seen_by_on_call { calls = rescued.call(question: "fail").spend.calls }

    expect([seen.size, calls.size]).to eq([1, 1])
  end
end

RSpec.describe DSPyRb::Module, "keeping the spend of a call that stopped" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_stopping_host(example) }

  it "gives a stopped call's model calls to on_call, and to the stop" do
    stopped = program do
      def forward(question:)
        @answer.call(question:)
      end
    end

    raised = nil

    seen = seen_by_on_call do
      stopped.call(question: "stop")
    rescue DSPyRb::Stopped => e
      raised = e
    end

    expect([seen.size, raised.spend.calls.size]).to eq([1, 1])
  end
end
