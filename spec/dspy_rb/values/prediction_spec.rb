# frozen_string_literal: true

require "yaml"

RSpec.describe DSPyRb::Prediction do
  it "is made as DSPy's is, its values read by name, having spent nothing" do
    prediction = described_class[answer: "Paris", passages: ["a"]]

    expect(prediction.answer).to eq("Paris")
    expect(prediction.to_h).to eq(answer: "Paris", passages: ["a"])
    expect(prediction.spend).to eq(DSPyRb::Spend.new)
  end

  it "refuses a key it does not have" do
    expect(described_class.valid?(values: {}, spend: DSPyRb::Spend.new, extra: 1)).to be(false)
  end

  it "takes a spend in a copy, leaving the values" do
    prediction = described_class[answer: "Paris"]

    expect(prediction.with_spend(DSPyRb::Spend.new(unrecorded: 1)).then { [_1.answer, _1.spend.unrecorded] })
      .to eq(["Paris", 1])
    expect { prediction.missing }.to raise_error(NoMethodError)
  end

  it "refuses an output one of its own readers would hide, however it is made" do
    hidden = "an output named spend would be hidden by DSPyRb::Prediction#spend: name it otherwise"

    expect { described_class[answer: "a secret", spend: 1] }.to raise_error(DSPyRb::Error, hidden)

    expect { described_class.new(values: { spend: "a secret" }, spend: DSPyRb::Spend.new) }
      .to raise_error(DSPyRb::Error, hidden)

    expect { described_class.of({ "to_h" => "a secret" }, DSPyRb::Spend.new) }
      .to raise_error(DSPyRb::Error, /\Aan output named to_h would be hidden/)
  end
end

RSpec.describe DSPyRb::Prediction, "made from a call's candidates" do
  it "holds each as a Prediction, frozen, DSPy's own types as its outputs hold them; one made here holds none" do
    typed = [DSPyRb::Wire::Typed.new(path: ["photo"], type: "Image")]
    shown = %w[a b].map { { photo: { "url" => "https://example.com/#{_1}.png" } } }
    candidates = shown.map { DSPyRb::Wire::Example.new(record: _1, typed:) }
    reply = DSPyRb::Wire::Completed.new(id: 1, outputs: shown.first, typed:, completions: candidates)
    made = described_class.completed(reply, DSPyRb::Spend.new)

    expect(made.completions.map { _1[:photo].url }).to eq(%w[https://example.com/a.png https://example.com/b.png])
    expect(made.completions).to be_frozen.and(all(be_a(described_class)))
    expect(described_class[answer: "Paris"].completions).to be_nil
  end

  it "shares its outputs with the one candidate a call of one gives, so it holds them once" do
    made = described_class.completed(DSPyRb::Wire::Completed.new(id: 1, outputs: { answer: +"Paris" }), DSPyRb::Spend.new)

    expect(made.completions.map(&:to_h)).to eq([{ answer: "Paris" }])
    expect(made.completions.first.answer).to equal(made.answer)
  end
end

RSpec.describe DSPyRb::Prediction, "given what is no name" do
  it "refuses an output named by it, by its class alone, never quoting the outputs" do
    expect { described_class.new(values: { 1 => "a secret" }, spend: DSPyRb::Spend.new) }
      .to raise_error(DSPyRb::Error, "a name is a String or a Symbol, not an Integer")
  end

  it "refuses a spend that is no Spend, by its class alone" do
    expect { described_class[answer: "Paris"].with_spend(5) }
      .to raise_error(DSPyRb::Error, "a Prediction's spend is a DSPyRb::Spend, not an Integer")
  end
end

RSpec.describe DSPyRb::Prediction, "read by name" do
  it "reads an output by [], as DSPy's pred[\"answer\"] does" do
    prediction = described_class[answer: "Paris", passages: [1]]

    expect([prediction[:answer], prediction["answer"], prediction[:passages]]).to eq(["Paris", "Paris", [1]])
    expect { prediction[:missing] }.to raise_error(KeyError, /missing/)
  end

  it "gives its outputs as a Hash, however it is asked for one" do
    prediction = described_class[answer: "Paris"]

    expect([prediction.to_h, prediction.to_hash]).to eq([{ answer: "Paris" }, { answer: "Paris" }])
  end

  it "gives each record in to_h as its fields' Hash, at any depth, as DSPy's toDict; to ** and patterns as it is" do
    contact = Support::Records::Contact.new(name: "Ana", stars: 4, urgency: "high")
    photo = DSPyRb::Values::Image.new(url: "https://example.com/a.png")
    prediction = described_class[clean: contact, all: [contact], photo:]

    expect(prediction.to_h).to eq(clean: contact.to_h, all: [contact.to_h], photo:)
    expect([{ **prediction }[:clean], (prediction in { clean: Support::Records::Contact })]).to eq([contact, true])
  end
end

RSpec.describe DSPyRb::Prediction, "holding what DSPy's own would" do
  it "keeps any object that is not one of JSON's by reference, as given and unfrozen, freezing only what it owns" do
    model = Struct.new(:name).new(+"a model")
    callable = proc { 1 }
    lock = Mutex.new
    prediction = described_class[model:, callable:, lock:, steps: [model, +"a step"]]
    held = [prediction.model, prediction.callable, prediction.lock, prediction.steps.first]

    expect(held.zip([model, callable, lock, model]).map { |kept, given| kept.equal?(given) }).to eq([true] * 4)
    expect([model.frozen?, model.name.frozen?, prediction.steps.frozen?, prediction.steps.last.frozen?])
      .to eq([false, false, true, true])
  end

  it "goes to YAML plain, its outputs as JSON carries them, so YAML.safe_load reads it back" do
    photo = DSPyRb::Values::Image.new(url: "https://example.com/a.png")

    expect(YAML.safe_load(YAML.dump(described_class[pic: photo, note: "a shelf"])))
      .to eq("pic" => { "url" => photo.url }, "note" => "a shelf")
  end
end

RSpec.describe DSPyRb::Prediction, "frozen through" do
  it "lets nothing to_h, values or a reader gives change it" do
    prediction = described_class[answer: +"4", steps: [{ said: +"two and two" }]]
    readers = [prediction.to_h, prediction.values, prediction.steps, prediction.spend.calls]

    expect(readers).to all(satisfy { Support::Frozen.through?(_1) })
    expect { prediction.to_h[:answer] << "!" }.to raise_error(FrozenError)
  end
end

RSpec.describe DSPyRb::Prediction, "holding a yes-or-no decision" do
  let(:no) { DSPyRb::Noul.new(confidence: 0.4, value: false, probability: 0.3) }

  let(:result) { described_class[urgent: no, reviewed: true, category: "bug"] }

  it "answers it by its name with ?, true or false, as it answers a plain true or false, and no other output so" do
    expect([result.urgent?, result.reviewed?, result.respond_to?(:urgent?), result.respond_to?(:category?)])
      .to eq([false, true, true, false])
    expect { result.category? }.to raise_error(NoMethodError)
  end

  it "refuses it read bare, naming both readers, and gives DSPy's own decision by []" do
    refusal = "urgent is a yes-or-no decision, and Ruby reads every object but nil and false as yes: ask " \
              "result.urgent? for true or false, or read result[:urgent] for its value, probability and confidence"

    expect { result.urgent }.to raise_error(DSPyRb::Error, refusal)
    expect([result[:urgent], result[:urgent].probability, result.category]).to eq([no, 0.3, "bug"])
  end

  it "gives its answer in to_h, and DSPy's decision to YAML and back to DSPy" do
    dump = { "confidence" => 0.4, "value" => false, "probability" => 0.3 }

    expect([result.to_h, result.to_hash]).to all(eq(urgent: false, reviewed: true, category: "bug").and(be_frozen))
    expect([(result in { urgent: false, category: "bug" }), (result in { urgent: true })]).to eq([true, false])
    expect(YAML.safe_load(YAML.dump(result))["urgent"]).to eq(dump)
    expect(DSPyRb::Values::Types.returned(result, "a forward").transform_values { _1.to_a.first })
      .to eq(prediction: [:urgent, dump], typed: DSPyRb::Wire::Typed[path: ["urgent"], type: "Noul"])
  end
end

RSpec.describe DSPyRb::Prediction, "in a pattern" do
  let(:result) { described_class[answer: "Paris"] }

  it "matches its values and spend where a pattern names them, as before 0.5.0" do
    expect([(result in { spend: DSPyRb::Spend }), (result in { values: { answer: String } })]).to eq([true, true])
  end

  it "matches its outputs alone under **nil or **rest" do
    expect([(result in { answer: String, **nil }), (result in { answer: String, **rest }) && rest]).to eq([true, {}])
  end
end

RSpec.describe DSPyRb::Prediction, "naming a yes-or-no output" do
  it "refuses a Noul whose name with ? Ruby already answers, naming that reader" do
    hidden = "an output named frozen would be hidden by DSPyRb::Prediction#frozen?: name it otherwise"
    no = DSPyRb::Noul.new(confidence: 0.4, value: false)

    expect { described_class[frozen: no] }.to raise_error(DSPyRb::Error, hidden)
  end

  it "keeps that name for any other output, a Boolean read by its name alone, as before 0.5.0" do
    expect([described_class[frozen: false].frozen, described_class[frozen: "x"].frozen]).to eq([false, "x"])
  end
end
