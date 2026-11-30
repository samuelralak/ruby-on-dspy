# frozen_string_literal: true

RSpec.describe DSPyRb::Execution::Optimization, "asking Python to compile" do
  include Support::CompilingHost

  around { |example| played(compiling_host, example) }

  let(:demo) { Support::CompilingHost::DEMO }

  def compile(student)
    options = DSPyRb::Wire::LabeledFewShotOptions.new(k: 1)

    described_class.new(options, DSPyRb::Wire::LabeledFewShotCompile.new({})).compile(student, [demo])
  end

  it "sends the optimizer, the student's parts, the trainset and the LM in force, and applies what comes back" do
    compiled = compile(Support::Programs::Answering.new)
    request = compiles.first
    sent = { optimizer: { name: "labeled_few_shot", k: 1 }, compiling: {}, trainset: [demo.wire.to_h] }

    expect(request.slice(:optimizer, :compiling, :trainset)).to eq(sent)
    expect(request.slice(:student, :lm).transform_values { _1.except(:parts, :options) })
      .to eq(student: { ruby: "Answering", compiled: [] }, lm: { model: "openai/task" })
    expect([compiled.compiled?, compiled.demos]).to eq([true, { "answer" => [demo] }])
  end

  it "names the compile gated while a gate is in force, as every request that may call a model is" do
    DSPyRb.context(before_call: ->(_) {}) { compile(DSPyRb::Predict["question -> answer"]) }

    compile(DSPyRb::Predict["question -> answer"])

    expect(compiles.map { _1[:gated] }).to eq([true, nil])
  end
end
