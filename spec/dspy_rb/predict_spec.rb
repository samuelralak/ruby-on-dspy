# frozen_string_literal: true

RSpec.describe DSPyRb::Predict, "as it is made" do
  it "takes a signature's string form, and its instructions raw" do
    predictor = described_class["question -> answer", instructions: "Answer.\n"]

    expect(predictor.signature.fields.map(&:name)).to eq(%w[question answer])
    expect(predictor.instruction).to eq("Answer.\n")
  end

  it "uses the signature's own instructions when none are given" do
    signature = Class.new(DSPyRb::Signature) do
      instructions "Classify the ticket."
      input :ticket
      output :category
    end

    expect(described_class[signature].instruction).to eq("Classify the ticket.")
  end

  it "refuses a misspelled option or an extra argument rather than dropping it" do
    expect { described_class["q -> a", instruction: "x"] }.to raise_error(Dry::Struct::Error, /:instruction/)
    expect { described_class["q -> a", "x"] }.to raise_error(ArgumentError)
    expect { described_class[Object] }.to raise_error(Dry::Struct::Error, /a signature is a DSPyRb::Signature class/)
  end
end

RSpec.describe DSPyRb::Predict, "copied and checked" do
  it "copies itself with new instructions, keeping the rest" do
    predictor = DSPyRb::ChainOfThought["q -> a", reasoning: :written]
    copy = predictor.with_instructions("New.")

    expect(copy).to be_a(DSPyRb::ChainOfThought)
    expect([copy.instruction, copy.reasoning]).to eq(["New.", :written])
    expect(predictor.given_instruction).to be_nil
  end

  it "refuses a reasoning DSPy has no form for" do
    expect { DSPyRb::ChainOfThought["q -> a", reasoning: :spoken] }.to raise_error(Dry::Struct::Error, /:reasoning/)
  end

  it "names the missing LM before it starts any Python" do
    DSPyRb::Runtime::Registry.shutdown

    expect { described_class["question -> answer"].call(question: "?") }.to raise_error(DSPyRb::Error, /no LM/)
    expect(DSPyRb::Runtime::Registry.instance_variable_get(:@current)).to be_nil
  end
end

RSpec.describe DSPyRb::Predict, "on a host" do
  include Support::Programs

  around { |example| on_completing_host(example) }

  it "sends its fields in order, and its instructions raw only when given" do
    described_class["question -> answer"].call(question: "?")
    described_class["question -> answer", instructions: "  Raw.\n"].call(question: "?")

    fields = [{ name: "question", role: "input" }, { name: "answer", role: "output" }]

    expect(Support.calls_asked(completing).map { _1[:predictor] }).to eq(
      [{ kind: "predict", fields: }, { kind: "predict", fields:, instructions: "  Raw.\n" }]
    )
  end

  it "reads DSPy's default back when given none" do
    expect(described_class["question -> answer"].instruction).to eq("Described by the host.")
  end

  it "gives its outputs and the model calls it made" do
    prediction = described_class["question -> answer"].call(question: "?")

    expect([prediction.answer, prediction.calls.size]).to eq(["ok", 1])
  end
end

RSpec.describe DSPyRb::Predict, "naming its instruction" do
  it "calls the text given here or in its signature, else nil, its given_instruction, and has no other reader" do
    signature = Class.new(DSPyRb::Signature) do
      instructions "From the signature."
      input :question
      output :answer
    end

    given = [
      described_class["q -> a"],
      described_class[signature],
      DSPyRb::ChainOfThought["q -> a", instructions: "Here."]
    ]

    expect(given.map(&:given_instruction)).to eq([nil, "From the signature.", "Here."])
    expect(given).to all(satisfy { !_1.respond_to?(:instructions) })
  end
end
