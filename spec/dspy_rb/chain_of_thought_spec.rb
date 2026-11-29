# frozen_string_literal: true

RSpec.describe DSPyRb::ChainOfThought do
  let(:host) { Support.completing_host }

  around { |example| fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task), &example) }

  it "asks DSPy for its ChainOfThought, with written reasoning only when asked" do
    described_class["question -> answer"].call(question: "?")
    described_class["question -> answer", reasoning: :written].call(question: "?")

    expect(Support.calls_asked(host).map { _1[:predictor].slice(:kind, :reasoning) }).to eq(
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
