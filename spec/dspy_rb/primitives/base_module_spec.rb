# frozen_string_literal: true

RSpec.describe "A predictor, keeping its state in a Hash", :one_python do
  let(:demo) { DSPyRb::Example[question: "What is 2+2?", answer: "4"] }

  it "dumps the state save writes less its versions, and loads it to a copy through JSON, leaving itself as it was" do
    plain = DSPyRb::ChainOfThought["question -> answer"]
    taught = DSPyRb::ChainOfThought["question -> answer", instructions: "Answer.", demos: [demo]]

    saved = Dir.mktmpdir do |folder|
      taught.save(File.join(folder, "taught.json"))
      JSON.parse(File.read(File.join(folder, "taught.json")))
    end

    loaded = plain.load_state(JSON.parse(JSON.generate(taught.dump_state)))

    expect(taught.dump_state).to eq(saved.except("metadata"))
    expect([loaded.class, loaded.given_instruction, loaded.demos]).to eq([DSPyRb::ChainOfThought, "Answer.", [demo]])
    expect([plain.given_instruction, plain.demos]).to eq([nil, []])
  end

  it "refuses what a loaded file's is refused for, and a state that is no Hash" do
    predictor = DSPyRb::Predict["question -> answer"]
    state = DSPyRb::Predict["question -> answer", demos: [demo]].dump_state

    state["demos"][0]["answer"] = DSPyRb::Values::Markers::TEXTS.join

    expect { predictor.load_state(state) }
      .to raise_error(DSPyRb::Error, /\Aan example holds DSPy's custom-type markers/)

    expect { predictor.load_state([]) }
      .to raise_error(DSPyRb::Error, "DSPyRb::Predict#load_state takes values as a Hash, not an Array")
  end
end

RSpec.describe "A state Hash, beside DSPy's own dump_state", :one_python do
  let(:demo) { DSPyRb::Example[question: "What is 2+2?", answer: "4"] }

  it "gives DSPy's own dump_state, and loads one DSPy gave" do
    dumped = Support.python_json(<<~PYTHON)
      import json, dspy
      taught = dspy.ChainOfThought(dspy.Signature("question -> answer", "Answer."))
      taught.predict.demos = [dspy.Example(question="What is 2+2?", answer="4")]
      print(json.dumps(taught.dump_state()))
    PYTHON

    taught = DSPyRb::ChainOfThought["question -> answer", instructions: "Answer.", demos: [demo]]
    loaded = DSPyRb::ChainOfThought["question -> answer"].load_state(dumped)

    expect(taught.dump_state).to eq(dumped)
    expect([loaded.given_instruction, loaded.demos]).to eq(["Answer.", [demo]])
  end

  it "reads its text back as UTF-8, whatever Ruby's default encoding" do
    default = Encoding.default_external

    Encoding.default_external = Encoding::US_ASCII

    expect(DSPyRb::Predict["question -> answer", instructions: "Réponds."].dump_state.dig("signature", "instructions"))
      .to eq("Réponds.")
  ensure
    Encoding.default_external = default
  end
end

RSpec.describe "A Module, keeping its state in a Hash", :one_python do
  include Support::Programs

  it "dumps the state save writes less its versions, and loads it in place, giving back itself" do
    program = nested_program
    state = taught_program.dump_state

    expect(state.keys).to eq(%w[first inner.answer.predict])
    expect(program.load_state(state)).to equal(program)
    expect(program.demos).to eq(taught_program.demos)
  end

  it "raises StateError for state it cannot hold, changing nothing, as for a file" do
    program = nested_program
    state = taught_program.dump_state

    state["first"]["signature"]["fields"][1]["prefix"] = "Reply:"

    expect { program.load_state(state) }
      .to raise_error(DSPyRb::StateError, "a Ruby program cannot hold the loaded first's signature.fields[1].prefix")

    expect(program.demos.values).to eq([[], []])
  end
end

RSpec.describe "A state Hash, with no file between", :one_python do
  it "dumps and loads with no temporary file" do
    allow(Tempfile).to receive(:create).and_raise(Errno::EROFS)
    taught = DSPyRb::Predict["question -> answer", instructions: "Answer."]

    expect(DSPyRb::Predict["question -> answer"].load_state(taught.dump_state).given_instruction).to eq("Answer.")
  end
end
