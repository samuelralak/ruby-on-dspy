# frozen_string_literal: true

RSpec.describe DSPyRb::Predict do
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

  it "copies itself with new instructions, keeping the rest" do
    predictor = DSPyRb::ChainOfThought["q -> a", reasoning: :written]
    copy = predictor.with_instructions("New.")

    expect(copy).to be_a(DSPyRb::ChainOfThought)
    expect([copy.instruction, copy.reasoning]).to eq(["New.", :written])
    expect(predictor.instructions).to be_nil
  end

  it "refuses a reasoning DSPy has no form for" do
    expect { DSPyRb::ChainOfThought["q -> a", reasoning: :spoken] }.to raise_error(Dry::Struct::Error, /:reasoning/)
  end
end
