# frozen_string_literal: true

RSpec.describe DSPyRb::Execution::Program, "described for a compile" do
  include Support::Programs

  def parts(program)
    described_class.new(program).description.parts.map { [_1.path, _1.predictor&.kind, _1.same] }
  end

  it "gives each predictor at the path it is held at, a later path naming the first" do
    held = [
      ["first", "predict", nil],
      ["inner.answer", "chain_of_thought", nil],
      ["again", nil, "first"]
    ]

    expect(parts(nested_program)).to eq(held)
  end

  it "gives a lone predictor as its own description" do
    predictor = DSPyRb::ChainOfThought["question -> answer"]

    expect(described_class.new(predictor).description).to equal(predictor.predictor)
  end

  it "gives its own mark, its compiled modules by path, and a compiled predictor in its own description" do
    described = described_class.new(compiled(compiled_parts)).description
    plain = described_class.new(nested_program).description

    expect([described.ruby, described.compiled, described.compiled_modules]).to eq(["Holding", true, %w[inner]])
    expect(described.parts.map { _1.predictor.compiled }).to eq([nil, true, true])
    expect([plain.compiled, plain.compiled_modules]).to eq([false, []])
  end
end

RSpec.describe DSPyRb::Execution::Program, "given a state read back" do
  include Support::Programs

  let(:demo) { DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question) }

  def state(*predictors, compiled: false)
    DSPyRb::Wire::ProgramState.new(predictors:, compiled:)
  end

  def read(name, instructions = nil)
    DSPyRb::Wire::PredictorState.new({ name:, instructions:, demos: [demo.wire] }.compact)
  end

  it "applies each predictor's demos, and its text only when sent, to a copy marked as DSPy marked the result" do
    program = nested_program
    read_back = state(read("first", "Answer."), read("inner.answer.predict"), compiled: true)
    copy = described_class.new(program).applied(read_back)

    expect([copy.class, copy.compiled?, copy.demos.values]).to eq([program.class, true, [[demo], [demo]]])
    expect(copy.named_predictors.map { _2.given_instruction }).to eq(["Answer.", nil])
    expect([program.compiled?, program.demos.values]).to eq([false, [[], []]])
  end

  it "applies a lone predictor's to a copy of its own kind, marked as DSPy marked the result" do
    predictor = DSPyRb::ChainOfThought["question -> answer", instructions: "Given."]
    kept = described_class.new(predictor).applied(state(read("predict"), compiled: true))
    sent = described_class.new(predictor).applied(state(read("predict", "New.")))

    expect([kept.class, kept.given_instruction, kept.demos, kept.compiled?, predictor.compiled?])
      .to eq([DSPyRb::ChainOfThought, "Given.", [demo], true, false])
    expect([sent.given_instruction, sent.compiled?]).to eq(["New.", false])
  end
end
