# frozen_string_literal: true

RSpec.describe DSPyRb::ChainOfThought do
  let(:host) { Support.completing_host }

  around { |example| played(host, example) }

  it "asks DSPy for its ChainOfThought, with written reasoning only when asked" do
    described_class["question -> answer"].call(question: "?")
    described_class["question -> answer", reasoning: :written].call(question: "?")

    expect(Support.calls_asked(host).map { _1[:program].slice(:kind, :reasoning) }).to eq(
      [{ kind: "chain_of_thought" }, { kind: "chain_of_thought", reasoning: "written" }]
    )
  end

  it "gives its reasoning beside its outputs" do
    expect(described_class["question -> answer"].call(question: "?").to_h).to eq(reasoning: "ok", answer: "ok")
  end

  it "goes by DSPy's name for its leaf inside a program" do
    program = Class.new(DSPyRb::Module) do
      def initialize
        super
        @think = DSPyRb::ChainOfThought["question -> answer"]
      end

      def forward(question:)
        @think.call(question:)
      end
    end.new

    expect(program.named_predictors.map(&:first)).to eq(["think.predict"])
    expect(program.call(question: "?").spend.calls.map(&:component)).to eq(["think.predict"])
  end
end

RSpec.describe DSPyRb::ChainOfThought, "asked for several candidates", :one_python do
  it "keeps DSPy's own types in each, its reasoning a Reasoning" do
    script(*%w[Paris Rome].map { { fields: { reasoning: "Because.", answer: _1 }, once: true } })

    result = DSPyRb.context(lm: DSPyRb.lm.copy(n: 2)) { described_class["question -> answer"].call(question: "?") }

    expect(result.completions.map { [_1[:reasoning].class, _1.answer] })
      .to eq([[DSPyRb::Values::Reasoning, "Paris"], [DSPyRb::Values::Reasoning, "Rome"]])
  end
end
