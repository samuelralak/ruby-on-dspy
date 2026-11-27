# frozen_string_literal: true

RSpec.describe DSPyRb::Signature do
  let(:ticket) do
    Class.new(described_class) do
      instructions "Classify the ticket."
      input :ticket, String, desc: "The customer's words."
      input :tags, DSPyRb::Types::List[String]
      output :category, DSPyRb::Types::Literal["billing", "bug"]
    end
  end

  it "keeps its fields in order, each with a type and a description only when given" do
    expect(ticket.fields.map(&:to_h)).to eq(
      [
        { name: "ticket", role: "input", type: "str", desc: "The customer's words." },
        { name: "tags", role: "input", type: "list[str]" },
        { name: "category", role: "output", type: 'Literal["billing", "bug"]' }
      ]
    )
    expect(ticket.instructions).to eq("Classify the ticket.")
  end

  it "starts a subclass with its parent's fields and instructions, leaving the parent as it was" do
    urgent = Class.new(ticket) { output :urgency }

    expect(urgent.fields.map(&:name)).to eq(%w[ticket tags category urgency])
    expect(urgent.instructions).to eq("Classify the ticket.")
    expect(ticket.fields.map(&:name)).to eq(%w[ticket tags category])
  end

  it "reads the string form as names only, each without a type" do
    signature = described_class.for("question, passages -> answer")

    expect(signature.fields.map(&:to_h)).to eq(
      [
        { name: "question", role: "input" },
        { name: "passages", role: "input" },
        { name: "answer", role: "output" }
      ]
    )
    expect(signature.instructions).to be_nil
  end

  it "refuses a string form that is not one arrow between names" do
    expect { described_class.for("question") }.to raise_error(ArgumentError, /"inputs -> outputs", not "question"/)
    expect { described_class.for("a -> b -> c") }.to raise_error(ArgumentError, /"inputs -> outputs"/)

    expect { described_class.for("question: str -> answer") }
      .to raise_error(
        ArgumentError,
        '"question: str" is not a field name DSPy takes (the string form names fields only)'
      )
  end

  it "refuses a repeated field, a type outside the vocabulary, and anything but a signature" do
    expect { Class.new(described_class) { 2.times { input :question } } }
      .to raise_error(ArgumentError, /already has a field question/)

    expect { Class.new(described_class) { input :when, Time } }
      .to raise_error(ArgumentError, /a field's type is String, Integer, Float, Types::Boolean, .* not Time/)

    expect { described_class.for(Object) }.to raise_error(ArgumentError, /a DSPyRb::Signature class or its string form/)
  end

  it "takes a signature class as it is" do
    expect(described_class.for(ticket)).to equal(ticket)
  end
end
