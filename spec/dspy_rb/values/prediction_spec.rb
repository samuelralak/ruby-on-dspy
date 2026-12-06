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
