# frozen_string_literal: true

require "open3"

RSpec.describe DSPyRb::Signature, "declared as a class" do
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
    expect([urgent.instructions, ticket.fields.size]).to eq(["Classify the ticket.", 3])
  end
end

RSpec.describe DSPyRb::Signature, "in its string form" do
  it "reads it as names only, each without a type" do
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

  it "refuses one that is not one arrow between names" do
    expect { described_class.for("question") }.to raise_error(ArgumentError, /"inputs -> outputs", not "question"/)
    expect { described_class.for("a -> b -> c") }.to raise_error(ArgumentError, /"inputs -> outputs"/)

    expect { described_class.for("question: str -> answer") }
      .to raise_error(ArgumentError, /"question: str" is not a field name DSPy takes \(the string form names fields/)
  end
end

RSpec.describe DSPyRb::Signature, "refusing" do
  it "refuses a repeated field, a type outside the vocabulary, and anything but a signature" do
    expect { Class.new(described_class) { 2.times { input :question } } }
      .to raise_error(ArgumentError, /already has a field question/)

    expect { Class.new(described_class) { input :when, Time } }
      .to raise_error(ArgumentError, /a field's type is String, Integer, Float, Types::Boolean, .* not Time/)

    expect { described_class.for(Object) }.to raise_error(ArgumentError, /a DSPyRb::Signature class or its string form/)

    expect { Class.new(described_class) { input :question, desc: 42 } }
      .to raise_error(DSPyRb::Error, /\A#<Class:.*>\.input cannot take desc as given\z/)
  end

  it "refuses instructions that are not text, as they are written" do
    expect { Class.new(described_class) { instructions 42 } }
      .to raise_error(ArgumentError, "instructions are text, not 42")
  end

  it "takes a signature class as it is" do
    signature = Class.new(described_class) { input :question }

    expect(described_class.for(signature)).to equal(signature)
  end
end

RSpec.describe DSPyRb::Signature, "naming fields" do
  it "refuses a field named as a Python keyword, in either form, and takes a soft keyword" do
    expect { Class.new(described_class) { input :from } }
      .to raise_error(ArgumentError, "\"from\" is a Python keyword: DSPy takes no field by that name")

    expect { described_class.parse("question -> class") }.to raise_error(ArgumentError, /"class" is a Python keyword/)
    expect(described_class.parse("match -> type").fields.map(&:name)).to eq(%w[match type])
  end

  it "knows Python's keywords as the environment's own Python does, no more and no fewer" do
    listed = "import keyword; print(*keyword.kwlist)"
    python, status = Open3.capture2(DSPyRb::Setup::Environment.python, "-I", "-c", listed)

    expect(status).to be_success
    expect(described_class::KEYWORDS).to eq(python.split)
  end
end

RSpec.describe DSPyRb::Signature, "naming outputs" do
  it "refuses an output a method of Prediction would hide, naming the field" do
    expect { Class.new(described_class) { output :values } }
      .to raise_error(DSPyRb::Error, /\Aan output named values would be hidden by DSPyRb::Prediction#values: name it/)

    expect { described_class.for("question -> spend") }.to raise_error(DSPyRb::Error, /output named spend/)
    expect { Class.new(described_class) { input :values } }.not_to raise_error
  end
end
