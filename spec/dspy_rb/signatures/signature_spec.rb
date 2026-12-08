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
    literal = "Decision_#{Digest::SHA256.hexdigest('["Literal",["billing","bug"]]')}"
    custom_types = { literal => { kind: "Literal", options: %w[billing bug] } }

    expect(ticket.fields.map(&:to_h)).to eq(
      [
        { name: "ticket", role: "input", type: "str", desc: "The customer's words." },
        { name: "tags", role: "input", type: "list[str]" },
        { name: "category", role: "output", type: literal, custom_types: }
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
    signature = described_class.for("question, passages -> answer", "DSPyRb::Predict")

    expect(signature.fields.map(&:to_h)).to eq(
      [
        { name: "question", role: "input" },
        { name: "passages", role: "input" },
        { name: "answer", role: "output" }
      ]
    )
    expect(signature.instructions).to be_nil
  end

  it "refuses one that is not one arrow between names, naming the builder given it" do
    refused = "DSPyRb::Predict takes a signature's string form as \"inputs -> outputs\", of names alone: a typed or " \
              "described field takes the class form"

    ["question", "a -> b -> c", "question: str -> answer"].each do |text|
      expect { described_class.for(text, "DSPyRb::Predict") }.to raise_error(DSPyRb::Error, refused)
    end
  end
end

RSpec.describe DSPyRb::Signature, "in its string form, naming a field it cannot take" do
  it "refuses it naming the builder given the string, never the class it makes" do
    expect { described_class.for("a, a -> b", "DSPyRb::Predict") }
      .to raise_error(DSPyRb::Error, "DSPyRb::Predict takes no second field named a")

    expect { described_class.for("question -> class", "DSPyRb::Predict") }
      .to raise_error(DSPyRb::Error, "DSPyRb::Predict takes no field named class, a Python keyword")

    expect { described_class.for("question -> spend", "DSPyRb::Predict") }.to raise_error(
      DSPyRb::Error,
      "an output named spend would be hidden by DSPyRb::Prediction#spend: name it otherwise in DSPyRb::Predict"
    )
  end
end

RSpec.describe DSPyRb::Signature, "refusing a declaration" do
  before { stub_const("TriageTicket", Class.new(described_class)) }

  it "refuses a repeated field, a name or a type outside the vocabulary, or a desc of no text, naming where" do
    expect { 2.times { TriageTicket.input :question } }
      .to raise_error(DSPyRb::Error, "TriageTicket.input takes no second field named question")

    expect { TriageTicket.input :"the ticket" }.to raise_error(
      DSPyRb::Error,
      "TriageTicket.input takes a name of letters, digits and underscores, not starting with a digit"
    )

    expect { TriageTicket.output :when, Time }
      .to raise_error(DSPyRb::Error, /\ATriageTicket\.output takes a type that is String, .* of those, not Time\z/)

    expect { TriageTicket.output :when, Time.at(0) }.to raise_error(DSPyRb::Error, /of those, not a Time\z/)
    expect { TriageTicket.input :ticket, desc: 42 }.to raise_error(DSPyRb::Error, /\ATriageTicket\.input cannot take/)
  end

  it "refuses instructions that are not text, as they are written" do
    expect { TriageTicket.instructions 42 }
      .to raise_error(DSPyRb::Error, "TriageTicket.instructions takes text, not an Integer")
  end

  it "names a subclass of no name as Ruby prints it" do
    unnamed = Class.new(described_class)

    expect { unnamed.instructions 42 }
      .to raise_error(DSPyRb::Error, /\A#<Class:0x\h+>\.instructions takes text, not an Integer\z/)

    expect { unnamed.output :from }
      .to raise_error(DSPyRb::Error, "#{unnamed}.output takes no field named from, a Python keyword")
  end
end

RSpec.describe DSPyRb::Signature, "given an output of media" do
  it "refuses it, told by its type, never its text, as DSPy would read it from the model's text" do
    stub_const("TriageTicket", Class.new(described_class))

    expect { TriageTicket.output :scans, DSPyRb::Types::List[DSPyRb::Types::Audio] }.to raise_error(
      DSPyRb::Error,
      "TriageTicket.output takes no Image, Audio or File, which DSPy would read from the model's text"
    )

    expect { TriageTicket.output :format, DSPyRb::Types::Literal["dspy.Audio"] }.not_to raise_error
  end
end

RSpec.describe DSPyRb::Signature, "given to a builder" do
  it "is a signature class as it is, or refused as anything else, naming the builder" do
    signature = Class.new(described_class) { input :question }

    expect(described_class.for(signature, "DSPyRb::Predict")).to equal(signature)

    expect { described_class.for(Object, "DSPyRb::Predict") }.to raise_error(
      DSPyRb::Error,
      "DSPyRb::Predict takes a signature as a DSPyRb::Signature class or its string form, not a Class"
    )
  end
end

RSpec.describe DSPyRb::Signature, "naming fields" do
  it "refuses a field named as a Python keyword, in either form, and takes a soft keyword" do
    stub_const("TriageTicket", Class.new(described_class))

    expect { TriageTicket.input :from }
      .to raise_error(DSPyRb::Error, "TriageTicket.input takes no field named from, a Python keyword")

    expect { described_class.for("question -> class", "DSPyRb::Predict") }
      .to raise_error(DSPyRb::Error, /\ADSPyRb::Predict takes no field named class, a Python keyword\z/)

    expect(described_class.for("match -> type", "DSPyRb::Predict").fields.map(&:name)).to eq(%w[match type])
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

    expect { described_class.for("question -> spend", "DSPyRb::Predict") }
      .to raise_error(DSPyRb::Error, /output named spend/)

    expect { Class.new(described_class) { input :values } }.not_to raise_error
  end

  it "refuses a Noul output whose name with ? Ruby answers, declared alone, Optional or with its answers" do
    hidden = /\Aan output named frozen would be hidden by DSPyRb::Prediction#frozen\?/
    noul = DSPyRb::Types::Noul
    declared = [noul, DSPyRb::Types::Optional[noul], noul[true => "Yes", false => "No"]]

    declared.each do |type|
      expect { Class.new(described_class) { output :frozen, type } }.to raise_error(DSPyRb::Error, hidden)
    end
  end

  it "keeps that name for any other output, a Boolean's among them, as before 0.5.0" do
    [DSPyRb::Types::Boolean, String].each do |type|
      expect { Class.new(described_class) { output :frozen, type } }.not_to raise_error
    end
  end
end

RSpec.describe DSPyRb::Signature, "naming an input DSPy reserves" do
  it "refuses it as an input in either form, and takes it as an output, and a judge's prediction as an input" do
    stub_const("TriageTicket", Class.new(described_class))

    expect { TriageTicket.input :config }
      .to raise_error(DSPyRb::Error, /\ATriageTicket\.input takes no input named config: DSPy reserves that name/)

    expect { described_class.for("demos -> answer", "DSPyRb::Predict") }
      .to raise_error(DSPyRb::Error, "DSPyRb::Predict takes no input named demos: DSPy reserves that name")

    expect(described_class.for("prediction -> config", "DSPyRb::Predict").fields.map(&:name))
      .to eq(%w[prediction config])
  end
end
