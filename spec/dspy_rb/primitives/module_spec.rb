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
      .to raise_error(DSPyRb::Error, /predictors' texts, demos and fields by name, as a Hash, not an Integer\z/)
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

RSpec.describe DSPyRb::Module, "its fields" do
  include Support::Programs

  it "gives each predictor's by its name, and copies itself with them by name, leaving the program as it was" do
    program = nested_program
    copy = program.with_fields("inner.answer.predict" => { answer: { instructions: "Is it?" } })

    expect(copy.fields).to eq("first" => {}, "inner.answer.predict" => { answer: { "instructions" => "Is it?" } })
    expect(program.fields.values).to eq([{}, {}])
  end

  it "refuses fields for a predictor it does not hold, or not given as a Hash" do
    expect { nested_program.with_fields("nope" => {}) }
      .to raise_error(DSPyRb::Error, "Support::Programs::Nested has no predictor named nope")

    expect { nested_program.with_fields("first" => [1]) }
      .to raise_error(DSPyRb::Error, "Support::Programs::Nested#with_fields takes values as a Hash, not an Array")
  end
end

RSpec.describe DSPyRb::Module, "loading its fields", :one_python do
  include Support::Programs

  it "loads each predictor's in place, as it loads the rest" do
    triage = DSPyRb::Predict[Support::Programs::Triage]
    desk = program { define_method(:initialize) { super().tap { @answer = triage } } }

    Dir.mktmpdir do |folder|
      path = File.join(folder, "desk.json")

      desk.with_fields("answer" => { urgent: { threshold: 0.8 } }).save(path)
      desk.load(path)
    end

    expect(desk.fields).to eq("answer" => { urgent: { "threshold" => 0.8 } })
  end
end

RSpec.describe DSPyRb::Module, "holding compiled parts" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  it "leaves a compiled module's predictors out of its readers, as DSPy does, but not a compiled Predict" do
    holding = compiled_parts

    expect([holding.named_predictors.map(&:first), holding.demos.keys]).to eq([%w[plain], %w[plain]])

    expect { holding.with_demos("thought.predict" => []) }
      .to raise_error(DSPyRb::Error, "Support::Programs::Holding has no predictor named thought.predict")
  end

  it "takes no mark from a program's own @compiled, so a program holding it still names its predictors" do
    own = Support::Programs::Answering.new.tap { _1.instance_variable_set(:@compiled, true) }

    expect([own.compiled?, Support::Programs::Holding.new(own, own, own).named_predictors.map(&:first)])
      .to eq([false, %w[inner.answer]])
  end

  it "still names each of their model calls in its spend" do
    calls = compiled_parts.call(question: "?").spend.calls

    expect(calls.map(&:component)).to eq(%w[inner.answer.predict thought.predict plain])
  end
end

RSpec.describe DSPyRb::Module, "saving DSPy's state", :one_python do
  include Support::Programs

  it "saves DSPy's own JSON state to the path named in full, though Python's working folder is another" do
    DSPyRb.start

    Dir.mktmpdir do |folder|
      Dir.chdir(folder) { taught_program.save("program.json") }

      saved = JSON.parse(File.read(File.join(folder, "program.json")))

      expect(saved.keys).to eq(%w[first inner.answer.predict metadata])
      expect(saved["first"].values_at("demos", "lm")).to eq([[{ "question" => "What is 2+2?", "answer" => "4" }], nil])
    end
  end

  it "refuses a predictor's LM holding a credential, naming the predictor and the option" do
    gateway = DSPyRb::LM["openai/gpt-4.1-mini", extra_headers: { "x-api-key" => "placeholder-secret" }]

    refusal = /\Aanswer\.predict's LM holds extra_headers, which save would write to the file: /

    expect { Support::Programs::Routed.new(nil, gateway).dump_state }.to raise_error(DSPyRb::Refused, refusal)
  end
end

RSpec.describe DSPyRb::Module, "loading DSPy's state", :one_python do
  include Support::Programs

  it "loads in place and gives back itself, each path to a predictor rebound, a copy made before left as it was" do
    program = nested_program
    copy = program.with_demos("first" => [])

    loaded = Dir.mktmpdir do |folder|
      path = Pathname(folder).join("program.json")

      taught_program.save(path)
      program.load(path)
    end

    expect(loaded).to equal(program)
    expect(program.instance_variable_get(:@again)).to equal(program.instance_variable_get(:@first))
    expect(program.demos).to eq(taught_program.demos)
    expect(program.named_predictors.map { _2.given_instruction }).to eq(["Answer in one word.", nil])
    expect(copy.demos.values).to eq([[], []])
  end
end

RSpec.describe DSPyRb::Module, "loading state it cannot hold", :one_python do
  include Support::Programs

  it "raises StateError, spending nothing and changing nothing" do
    program = nested_program

    Dir.mktmpdir do |folder|
      path = File.join(folder, "program.json")

      taught_program.save(path)
      File.write(path, File.read(path).sub('"Answer:"', '"Reply:"'))

      expect { program.load(path) }.to raise_error(
        DSPyRb::StateError,
        "a Ruby program cannot hold the loaded first's signature.fields[1].prefix"
      ) { expect(_1.spend.calls).to eq([]) }
    end

    expect(program.demos.values).to eq([[], []])
  end
end

RSpec.describe DSPyRb::Module, "saving and loading a pickle" do
  include Support::Programs

  it "is refused before Python starts: a path not .json in full, save_program: true, or a path Ruby cannot take" do
    DSPyRb::Runtime::Registry.shutdown

    program = nested_program
    json = "DSPy's JSON state: the path must end in .json"

    Dir.mktmpdir do |folder|
      Dir.chdir(folder) do
        ["program.pkl", "program.pkl/.", "./program.pkl", Pathname("program.pkl/a/.."), "program.PKL"].each do |path|
          expect { program.save(path) }.to raise_error(DSPyRb::Error, "#{program.class}#save writes #{json}")
          expect { program.load(path) }.to raise_error(DSPyRb::Error, "#{program.class}#load reads #{json}")
        end

        expect { program.save("program", save_program: true) }.to raise_error(
          DSPyRb::Error,
          "#{program.class}#save saves DSPy's JSON state, never a pickle: save_program: true is refused"
        )
      end
    end

    expect { program.load(:"program.json") }
      .to raise_error(DSPyRb::Error, "#{program.class}#load takes a path as a String or a Pathname, not a Symbol")

    ["~ruby-on-dspy-no-such-user/program.json", "program\0.json"].product(%i[save load]).each do |path, method|
      expect { program.public_send(method, path) }
        .to raise_error(DSPyRb::Error, /\A#{program.class}##{method} can't use this path: .+ null byte\z/)
    end

    expect(DSPyRb::Runtime::Registry.instance_variable_get(:@current)).to be_nil
  end
end

RSpec.describe DSPyRb::Module, "saving and loading at a path object" do
  include Support::Programs

  it "takes anything with to_path or to_str, and refuses a to_path that gives no String as plainly as a bad path" do
    program = nested_program
    json = "DSPy's JSON state: the path must end in .json"

    %i[to_path to_str].map { Struct.new(_1).new("program.pkl") }.each do |path|
      expect { program.save(path) }.to raise_error(DSPyRb::Error, "#{program.class}#save writes #{json}")
      expect { program.load(path) }.to raise_error(DSPyRb::Error, "#{program.class}#load reads #{json}")
    end

    expect { program.save(Struct.new(:to_path).new(42)) }
      .to raise_error(DSPyRb::Error, /\A#{program.class}#save can't use this path: /)
  end
end

RSpec.describe DSPyRb::Module, "saving to a folder that isn't there" do
  include Support::Programs

  it "is refused before Python starts, never naming the path, and nothing is written" do
    DSPyRb::Runtime::Registry.shutdown

    program = nested_program

    Dir.mktmpdir do |folder|
      missing = File.join(folder, "state")

      expect { program.save(Pathname(missing).join("program.json")) }
        .to raise_error(DSPyRb::Error, "#{program.class}#save finds no folder for the path: create it first")

      expect(Dir.children(folder)).to eq([])
    end

    expect(DSPyRb::Runtime::Registry.instance_variable_get(:@current)).to be_nil
  end
end

RSpec.describe DSPyRb::Module, "its public methods" do
  it "are DSPy's API alone, how it walks and marks its parts kept to the gem" do
    expect(described_class.public_instance_methods - Object.public_instance_methods)
      .to match_array(
        %i[
          call
          forward
          named_predictors
          instructions
          with_instructions
          demos
          with_demos
          fields
          with_fields
          lm
          with_lm
          compiled?
          save
          load
          dump_state
          load_state
          detailed_results
        ]
      )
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

RSpec.describe DSPyRb::Module, "with an LM for its predictors", :one_python do
  include Support::Programs

  let(:own) { DSPyRb::DummyLM[[{ answer: "Lyon" }, { answer: "Nice" }, { answer: "Paris" }]] }

  it "sets every predictor's on a copy, reads the one they hold, and raises where they hold several" do
    copy = nested_program.with_lm(own)
    thought = DSPyRb::ChainOfThought["question -> answer", lm: own]
    several = "Support::Programs::Holding holds no predictor, or its predictors hold several LMs"

    expect([copy.named_predictors.map { _2.lm }.uniq, copy.lm, nested_program.lm]).to eq([[own], own, nil])

    expect { Support::Programs::Holding.new(Support::Programs::Inner.new, thought, thought).lm }
      .to raise_error(DSPyRb::Error, several)
  end

  it "has each predictor answer from its own DummyLM's list under an evaluate, ahead of the one in force" do
    script({ fields: { answer: "In force." } })

    example = DSPyRb::Example[question: "?", answer: "Paris"].with_inputs(:question)
    metric = ->(gold, predicted, _ = nil) { gold.answer == predicted.answer }
    evaluate = DSPyRb::Evaluate[devset: [example], metric:]
    alone = DSPyRb::Predict["question -> answer", lm: DSPyRb::DummyLM[[{ answer: "Paris" }]]]

    predicts = Array.new(3) { DSPyRb::Predict["question -> answer"] }
    program = Support::Programs::Holding.new(*predicts).with_lm(own)

    expect([program, alone].map { evaluate.call(_1).score }).to eq([100.0, 100.0])
    expect(recorded).to eq([])
  end
end

RSpec.describe DSPyRb::Module, "whose predictors hold LMs of their own", :one_python do
  let(:query) { DSPyRb::LM["openai/gpt-4.1-mini", temperature: 0.1] }

  let(:answer) { DSPyRb::LM["openai/gpt-4.1-nano"] }

  it "gives each its own back from state naming none and from a compile, though DSPy's copies hold none" do
    program = Support::Programs::Routed.new(query, answer)
    state = program.dump_state.transform_values { _1.merge("lm" => nil) }
    trainset = [DSPyRb::Example[question: "?", query: "Sum.", answer: "4"].with_inputs(:question)]
    compiled = DSPyRb::LabeledFewShot[k: 1].compile(program, trainset:)

    expect([program.load_state(state), compiled].map { |each| each.named_predictors.map { _2.lm } })
      .to eq([[query, answer], [query, answer]])
  end
end
