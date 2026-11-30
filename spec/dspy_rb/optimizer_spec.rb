# frozen_string_literal: true

RSpec.describe DSPyRb::Optimizer, "compiling, by DSPy", :one_python do
  let(:optimizer) { DSPyRb::LabeledFewShot[k: 1] }

  let(:trainset) { [DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)] }

  it "gives a copy of the student's own class, the student left as it was" do
    student = Support::Programs::Nested.new
    compiled = optimizer.compile(student, trainset:)

    expect([compiled.class, compiled.equal?(student), compiled.compiled?]).to eq([student.class, false, false])
    expect([compiled.demos.values, student.demos.values]).to eq([[trainset, trainset], [[], []]])
  end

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
    student = DSPyRb::Predict["question -> answer", demos: trainset]

    expect(optimizer.compile(student, trainset: []).demos).to eq([])
  end
end

RSpec.describe DSPyRb::Optimizer, "compiling a program that holds compiled modules", :one_python do
  include Support::Programs

  let(:trainset) { [DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)] }

  it "freezes a compiled module held at self, a name DSPy gives a program itself, and not the program" do
    student = program do
      def initialize
        super
        @self = Support::Programs::Inner.new.__send__(:with_compiled, true)
      end
    end

    compiled = DSPyRb::LabeledFewShot[k: 1].compile(student, trainset:)

    expect([compiled.compiled?, compiled.demos.keys]).to eq([false, %w[answer]])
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
  let(:optimizer) { DSPyRb::LabeledFewShot[] }

  it "refuses a student that is no program, or a trainset of anything but Examples, by class alone" do
    expect { optimizer.compile("a secret", trainset: []) }.to raise_error(
      DSPyRb::Error,
      "DSPyRb::LabeledFewShot#compile compiles a DSPyRb::Predict, its kinds or a Module, not a String"
    )

    expect { optimizer.compile(DSPyRb::Predict["q -> a"], trainset: [{ q: "a secret" }]) }
      .to raise_error(DSPyRb::Error, "examples come as an Array of DSPyRb::Example: item 0 is a Hash")
  end

  it "is made by new only from its options' description, which `[]` makes" do
    expect { DSPyRb::LabeledFewShot.new(k: 2) }
      .to raise_error(DSPyRb::Error, "DSPyRb::LabeledFewShot.new cannot take the value given")
  end
end
