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
    bare = program { define_method(:forward) { |question:| question } }

    expect { bare.call(question: "?") }
      .to raise_error(DSPyRb::Error, "#{bare.class}#forward returned a String, not a DSPyRb::Prediction")
  end

  it "refuses to be called with no forward of its own, or copied for no predictor, naming its class" do
    unwritten = program

    expect { unwritten.call(question: "?") }.to raise_error(DSPyRb::Error, "#{unwritten.class} defines no forward")

    expect { unwritten.with_instructions("nope" => "A.") }
      .to raise_error(DSPyRb::Error, "#{unwritten.class} has no predictor named nope")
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

RSpec.describe DSPyRb::Module, "holding compiled parts" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  it "leaves a compiled module's predictors out of its readers, as DSPy does, but not a compiled Predict" do
    holding = compiled_parts

    expect([holding.named_predictors.map(&:first), holding.demos.keys, holding.instructions.keys])
      .to eq([%w[plain], %w[plain], %w[plain]])

    expect { holding.with_demos("thought.predict" => []) }
      .to raise_error(DSPyRb::Error, "Support::Programs::Holding has no predictor named thought.predict")
  end

  it "still names each of their model calls in its spend" do
    calls = compiled_parts.call(question: "?").spend.calls

    expect(calls.map(&:component)).to eq(%w[inner.answer.predict thought.predict plain])
  end

  it "walks every part by its path, a module before its own, or only those DSPy's optimizers see" do
    every = []
    seen = []

    compiled_parts.walk { |path, part| every << [path, part.compiled?] }

    compiled_parts.walk(frozen: false) { |path, _| seen << path }

    expect(every).to eq([["inner", true], ["inner.answer", false], ["thought", true], ["plain", true]])
    expect(seen).to eq(%w[plain])
  end
end

RSpec.describe DSPyRb::Module, "compiled" do
  include Support::Programs

  it "is not, until a copy is marked, which leaves the program as it was" do
    program = nested_program
    copy = program.with_compiled(true)

    expect([program.compiled?, copy.compiled?, copy.with_compiled(false).compiled?]).to eq([false, true, false])
    expect(copy.named_predictors.map(&:first)).to eq(%w[first inner.answer.predict])
  end

  it "refuses a mark that is no Boolean" do
    expect { nested_program.with_compiled("yes") }
      .to raise_error(DSPyRb::Error, "Support::Programs::Nested#with_compiled cannot take the value given")
  end
end

RSpec.describe DSPyRb::Module, "beside other failures" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_failing_host(example) }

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

  around { |example| on_failing_host(example) }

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
