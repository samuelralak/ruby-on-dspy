# frozen_string_literal: true

RSpec.describe DSPyRb::Execution::Program, "described for a compile" do
  include Support::Programs

  it "gives each predictor at the path it is held at, a later path naming the first" do
    parts = described_class.new(parts_of(nested_program)).description.parts
    held = [
      ["first", "predict", nil],
      ["inner.answer", "chain_of_thought", nil],
      ["again", nil, "first"]
    ]

    expect(parts.map { [_1.path, _1.predictor&.kind, _1.same] }).to eq(held)
  end

  it "gives its own mark, its compiled modules by path, and a compiled predictor in its own description" do
    described = described_class.new(parts_of(compiled(compiled_parts))).description
    plain = described_class.new(parts_of(nested_program)).description

    expect([described.ruby, described.compiled, described.compiled_modules]).to eq(["Holding", true, %w[inner]])
    expect(described.parts.map { _1.predictor.compiled }).to eq([nil, true, true])
    expect([plain.compiled, plain.compiled_modules]).to eq([false, []])
  end
end

RSpec.describe DSPyRb::Execution::Program, "for a predictor of the user's own" do
  include Support::Programs

  it "keeps one with a forward of its own a predictor, by its class" do
    custom = Class.new(DSPyRb::Predict) do
      def forward(**)
        nil
      end
    end

    predictor = custom["question -> answer"]

    expect(described_class.new(parts_of(predictor)).description).to eq(predictor.predictor)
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
    copy = described_class.new(parts_of(program)).applied(read_back)

    expect([copy.class, copy.compiled?, copy.demos.values]).to eq([program.class, true, [[demo], [demo]]])
    expect(copy.named_predictors.map { _2.given_instruction }).to eq(["Answer.", nil])
    expect([program.compiled?, program.demos.values]).to eq([false, [[], []]])
  end

  it "applies a lone predictor's to a copy of its own kind, marked as DSPy marked the result" do
    predictor = DSPyRb::ChainOfThought["question -> answer", instructions: "Given."]
    kept = described_class.new(parts_of(predictor)).applied(state(read("predict"), compiled: true))
    sent = described_class.new(parts_of(predictor)).applied(state(read("predict", "New.")))

    expect([kept.class, kept.given_instruction, kept.demos, kept.compiled?, predictor.compiled?])
      .to eq([DSPyRb::ChainOfThought, "Given.", [demo], true, false])
    expect([sent.given_instruction, sent.compiled?]).to eq(["New.", false])
  end
end

RSpec.describe DSPyRb::Execution::Program, "given decision settings read back" do
  include Support::Programs

  it "applies each predictor's only when sent, nil dropping one, as with_fields takes them" do
    held = { answer: { "threshold" => 0.5 } }
    program = nested_program.with_fields("first" => held, "inner.answer.predict" => held)
    sent = { name: "first", demos: [], decisions: { answer: nil, other: held[:answer] } }
    predictors = [sent, { name: "inner.answer.predict", demos: [] }]
    copy = described_class.new(parts_of(program)).applied(DSPyRb::Wire::ProgramState.new(predictors:, compiled: false))

    expect(copy.fields).to eq("first" => { other: held[:answer] }, "inner.answer.predict" => held)
  end
end
