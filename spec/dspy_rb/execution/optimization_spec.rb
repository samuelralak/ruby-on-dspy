# frozen_string_literal: true

RSpec.describe DSPyRb::Execution::Optimization, "asking Python to compile" do
  include Support::CompilingHost
  include Support::Programs

  around { |example| played(compiling_host, example) }

  let(:demo) { DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question) }

  def compile(student, trainset = [demo])
    options = DSPyRb::Wire::LabeledFewShotOptions.new(k: 1)

    described_class.new(options, DSPyRb::Wire::LabeledFewShotCompile.new({})).compile(parts_of(student), trainset)
  end

  it "sends the optimizer, its compile's options by its name, the student's parts, the trainset and the LM in force" do
    compile(Support::Programs::Answering.new)
    request = Support.calls_asked(compiling_host, "compile").first
    sent = { optimizer: { name: "labeled_few_shot", k: 1 }, trainset: [demo.wire.to_h] }

    expect(request.slice(:optimizer, :compiling, :trainset)).to eq(compiling: { name: "labeled_few_shot" }, **sent)
    expect(request.slice(:student, :lm).transform_values { _1.except(:parts, :options) })
      .to eq(student: { ruby: "Answering", compiled: false, compiled_modules: [] }, lm: { model: "openai/task" })
  end

  it "raises a CompileError for state no Ruby program can hold, saying what, with all the compile spent" do
    expect { compile(Support::Programs::Answering.new, []) }
      .to raise_error(DSPyRb::CompileError, Support::CompilingHost::UNFIT) { expect(_1.spend.unrecorded).to eq(1) }
  end

  it "names the compile gated while a gate is in force, as every request that may call a model is" do
    DSPyRb.context(before_call: ->(_) {}) { compile(DSPyRb::Predict["question -> answer"]) }

    compile(DSPyRb::Predict["question -> answer"])

    expect(Support.calls_asked(compiling_host, "compile").map { _1[:gated] }).to eq([true, nil])
  end
end
