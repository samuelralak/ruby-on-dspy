# frozen_string_literal: true

RSpec.describe DSPyRb::Optimizer, "compiling, by DSPy", :one_python do
  let(:optimizer) { DSPyRb::LabeledFewShot[k: 1] }

  let(:trainset) { [DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)] }

  it "compiles a lone predictor of each kind into a copy of its kind, a ReAct keeping its tools" do
    tools = [Support::Programs::SearchDocs.new]
    students = [
      DSPyRb::Predict["question -> answer"],
      DSPyRb::ChainOfThought["question -> answer", instructions: "Answer."],
      DSPyRb::ReAct["question -> answer", tools:]
    ]
    compiled = students.map { optimizer.compile(_1, trainset:) }

    expect(compiled.map { [_1.class, _1.demos] }).to eq(students.map { [_1.class, trainset] })
    expect([compiled[1].given_instruction, compiled.last.tools]).to eq(["Answer.", tools])
  end

  it "drops the demos a student held, as DSPy's own copy does, though the trainset is empty" do
    expect(optimizer.compile(DSPyRb::Predict["question -> answer", demos: trainset], trainset: []).demos).to eq([])
  end
end

RSpec.describe DSPyRb::Optimizer, "compiling a program that holds compiled modules", :one_python do
  include Support::Programs

  let(:trainset) { [DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)] }

  it "freezes a compiled module held at self, a name DSPy gives a program itself, and not the program" do
    held = compiled(Support::Programs::Inner.new)
    student = Support::Programs::Answering.new.tap { _1.instance_variable_set(:@self, held) }
    copy = DSPyRb::LabeledFewShot[k: 1].compile(student, trainset:)

    expect([copy.compiled?, copy.demos.keys]).to eq([false, %w[answer]])
  end

  it "gives demos where both sides name a predictor, a compiled module keeping its own, as DSPy does" do
    old = DSPyRb::Example[question: "Before?", answer: "old"].with_inputs(:question)
    own = DSPyRb::Predict["question -> answer", demos: [old]]
    shared = DSPyRb::ChainOfThought["question -> answer"]
    frozen = compiled(Support::Programs::Holding.new(own, shared, own))
    student = Support::Programs::Holding.new(frozen, shared, DSPyRb::Predict["question -> answer"])
    copy = DSPyRb::LabeledFewShot[k: 1].compile(student, trainset:)

    expect(copy.demos).to eq("thought.predict" => trainset, "plain" => trainset)
    expect(copy.instance_variable_get(:@inner).demos).to eq("inner" => [old], "thought.predict" => trainset)
  end
end

RSpec.describe DSPyRb::Optimizer, "given what it cannot compile" do
  it "refuses a misspelled option, one its compile does not take, or a student that is no program, naming each" do
    optimizer = DSPyRb::LabeledFewShot[]

    expect { DSPyRb::LabeledFewShot[kk: 2] }.to raise_error(DSPyRb::Error, "DSPyRb::LabeledFewShot takes no kk")

    expect { optimizer.compile(DSPyRb::Predict["q -> a"], trainset: [], valset: []) }
      .to raise_error(DSPyRb::Error, "DSPyRb::LabeledFewShot#compile takes no valset")

    expect { optimizer.compile("a secret", trainset: []) }.to raise_error(
      DSPyRb::Error,
      "DSPyRb::LabeledFewShot#compile compiles a DSPyRb::Predict, its kinds or a Module, not a String"
    )
  end
end

RSpec.describe DSPyRb::Optimizer, "and the wire" do
  it "lists each optimizer's options and its compile's, all a compile request takes, and nothing else" do
    optimizers = described_class.subclasses

    expect([DSPyRb::Wire::OPTIMIZER_OPTIONS, DSPyRb::Wire::COMPILE_OPTIONS])
      .to eq([optimizers.map { _1::OPTIONS }, optimizers.map { _1::COMPILING }])
  end
end
