# frozen_string_literal: true

RSpec.describe DSPyRb::Example do
  let(:example) { described_class[question: "What is 2+2?", answer: "4", dspy_uuid: "u-1"] }

  it "is made as DSPy's is, its fields kept in order, dspy_ ones too" do
    expect(example.record).to eq(question: "What is 2+2?", answer: "4", dspy_uuid: "u-1")
    expect(example.input_keys).to be_nil
    expect(described_class).to equal(DSPyRb::Values::Example)
  end

  it "reads a field by [] as DSPy's get, nil when absent, by fetch raising when absent, and by name" do
    expect([example[:question], example["answer"], example[:missing]]).to eq(["What is 2+2?", "4", nil])
    expect(example.fetch(:answer)).to eq("4")
    expect { example.fetch(:missing) }.to raise_error(KeyError, /missing/)
    expect([example.fetch(:missing, "a default"), example.fetch("missing") { "#{_1} from a block" }])
      .to eq(["a default", "missing from a block"])
    expect(example.question).to eq("What is 2+2?")
    expect { example.missing }.to raise_error(NoMethodError)
  end

  it "hides dspy_ fields from keys, values, items and size, as DSPy does, and shows them when asked" do
    expect([example.keys, example.values, example.size]).to eq([%i[question answer], ["What is 2+2?", "4"], 2])
    expect(example.items).to eq([[:question, "What is 2+2?"], [:answer, "4"]])
    expect(example.keys(include_dspy: true)).to eq(%i[question answer dspy_uuid])
    expect([example.key?(:dspy_uuid), example.key?("question"), example.key?(:missing)]).to eq([true, true, false])
  end
end

RSpec.describe DSPyRb::Example, "split into inputs and labels" do
  let(:example) { described_class[question: "What is 2+2?", answer: "4", dspy_uuid: "u-1"] }

  it "gives its inputs and labels once its input keys are set, keeping them on its inputs" do
    tagged = example.with_inputs(:question, "question")

    expect(tagged.input_keys).to eq([:question])
    expect([tagged.inputs.to_h, tagged.inputs.input_keys]).to eq([{ question: "What is 2+2?" }, [:question]])
    expect([tagged.labels.to_h, tagged.labels.input_keys]).to eq([{ answer: "4", dspy_uuid: "u-1" }, nil])
    expect { example.inputs }.to raise_error(DSPyRb::Error, /with_inputs/)
    expect { example.labels }.to raise_error(DSPyRb::Error, /with_inputs/)
  end

  it "keeps its own order of fields in its inputs, whatever order they were named in" do
    expect(described_class[a: 1, b: 2, c: 3].with_inputs(:c, :a).inputs.keys).to eq(%i[a c])
  end

  it "copies itself with fields changed or added, and without fields, keeping its input keys" do
    tagged = example.with_inputs(:question)

    expect([tagged.copy(answer: "5", source: "web").record, tagged.copy.input_keys]).to eq(
      [{ question: "What is 2+2?", answer: "5", dspy_uuid: "u-1", source: "web" }, [:question]]
    )
    expect([tagged.without(:dspy_uuid, "answer").record, tagged.without(:answer).input_keys])
      .to eq([{ question: "What is 2+2?" }, [:question]])
    expect { example.without(:missing) }.to raise_error(KeyError, /missing/)
  end
end

RSpec.describe DSPyRb::Example, "given input keys that are no names" do
  it "refuses each by its class alone, as a field's name is" do
    expect { described_class[question: "?"].with_inputs(:question, 1) }
      .to raise_error(DSPyRb::Error, "a name is a String or a Symbol, not an Integer")
  end
end

RSpec.describe DSPyRb::Example, "compared and checked" do
  let(:example) { described_class[question: "What is 2+2?", answer: "4", dspy_uuid: "u-1"] }

  it "equals another by its fields alone, as DSPy's does, and gives them as a Hash however asked" do
    tagged = example.with_inputs(:question)

    expect(tagged).to eq(example)
    expect([tagged.eql?(example), tagged.hash == example.hash, [tagged, example].uniq.size]).to eq([true, true, 1])
    expect(example).not_to eq(example.copy(answer: "5"))
    expect([example.to_h, example.to_hash]).to eq([example.record, example.record])
    expect(->(**fields) { fields }.call(**example.with_inputs(:question).inputs)).to eq(question: "What is 2+2?")
  end

  it "refuses a field one of its readers would hide, and a value JSON cannot carry, naming where, however made" do
    hidden = "a field named values would be hidden by DSPyRb::Example#values: name it otherwise"

    expect { described_class[question: "a secret", values: 1] }.to raise_error(DSPyRb::Error, hidden)
    expect { described_class.new(record: { values: "a secret" }) }.to raise_error(DSPyRb::Error, hidden)
    expect { example.copy(record: "a secret") }.to raise_error(DSPyRb::Error, /\Aa field named record would be hidden/)

    expect { described_class.new(record: { asked: { at: Time.at(0) } }) }
      .to raise_error(DSPyRb::Error, /asked.at is a Time/)

    expect { described_class.new(record: { 1 => "a secret" }) }
      .to raise_error(DSPyRb::Error, "a name is a String or a Symbol, not an Integer")
  end

  it "crosses the wire as its record and its input keys, and comes back the same" do
    tagged = example.with_inputs(:question)

    expect(tagged.wire).to eq(DSPyRb::Wire::Example.new(record: example.record, input_keys: ["question"]))
    expect(example.wire.to_h).to eq(record: example.record)
    expect([described_class.of(tagged.wire), described_class.of(tagged.wire).input_keys]).to eq([tagged, [:question]])
  end
end

RSpec.describe DSPyRb::Example, "in a pattern" do
  let(:example) { described_class[question: "What is 2+2?", answer: "4"].with_inputs(:question) }

  it "matches its fields, and its record and input keys where a pattern names them, as before 0.5.0" do
    named = [(example in { record: { answer: "4" } }), (example in { input_keys: [:question] })]

    expect([(example in { question: String, answer: "4" }), *named]).to eq([true, true, true])
    expect((described_class[question: "?"] in { input_keys: nil })).to be(false)
  end

  it "matches its fields alone under **nil or **rest" do
    expect([(example in { question: String, answer: "4", **nil }), (example in { question: String, **rest }) && rest])
      .to eq([true, { answer: "4" }])
  end
end

RSpec.describe DSPyRb::Example, "given DSPy's own types" do
  it "holds an image, audio or file, in its fields or a history, which crosses the wire and comes back the same" do
    photo = DSPyRb::Values::Image.new(url: "https://example.com/a.png")
    example = described_class[photo:, history: DSPyRb::History[messages: [{ photo: }]]]

    expect(described_class.of(example.wire)).to eq(example)
    expect([example[:photo], example[:history].messages.first["photo"]]).to all(be_frozen.and(eq(photo)))
  end

  it "gives each record in to_h as its fields' Hash, frozen, as DSPy's toDict; to ** and patterns as it is" do
    contact = Support::Records::Contact.new(name: "Ana", stars: 4, urgency: "high")
    example = described_class[contact:, contacts: [contact], history: DSPyRb::History[messages: []]]

    expect(example.to_h).to eq(contact: contact.to_h, contacts: [contact.to_h], history: example[:history])
    expect([example.to_h[:history].class, Support::Frozen.through?(example.to_h)]).to eq([DSPyRb::History, true])
    expect([{ **example }[:contact], (example in { contact: Support::Records::Contact })]).to eq([contact, true])
  end

  it "holds a tool's Prediction in a history, which crosses the wire and comes back the same" do
    example = described_class[history: DSPyRb::History[messages: [{ found: DSPyRb::Prediction[note: "a shelf"] }]]]

    expect(described_class.of(example.wire)).to eq(example)
  end
end

RSpec.describe DSPyRb::Example, "given text holding DSPy's custom-type markers" do
  it "refuses it, by place alone" do
    expect { described_class[question: "?", answer: "<<CUSTOM-TYPE-END-IDENTIFIER>>"] }
      .to raise_error(DSPyRb::Error, /\Aan example holds DSPy's custom-type markers/)
  end
end

RSpec.describe DSPyRb::Example, "frozen through" do
  it "lets nothing to_h, values or a reader gives change it, and leaves the caller's own as given" do
    given = +"What is 2+2?"
    example = described_class[question: given, tags: [+"math"]].with_inputs(:question)
    readers = [example.to_h, example[:tags], example.input_keys, example.inputs.to_h, example.labels.to_h]

    expect(readers + example.values + example.keys).to all(satisfy { Support::Frozen.through?(_1) })
    expect { example.to_h[:question] = "?" }.to raise_error(FrozenError)
    expect(given.frozen?).to be(false)
  end
end
