# frozen_string_literal: true

RSpec.describe DSPyRb::Prediction do
  it "is made as DSPy's is, its values read by name, having spent nothing" do
    prediction = described_class[answer: "Paris", passages: ["a"]]

    expect(prediction.answer).to eq("Paris")
    expect(prediction.to_h).to eq(answer: "Paris", passages: ["a"])
    expect(prediction.spend).to eq(DSPyRb::Spend.new)
  end

  it "refuses a key it does not have" do
    expect { described_class.new(values: {}, spend: DSPyRb::Spend.new, extra: 1) }
      .to raise_error(Dry::Struct::Error, /:extra/)
  end

  it "takes a spend in a copy, leaving the values" do
    prediction = described_class[answer: "Paris"]

    expect(prediction.with_spend(DSPyRb::Spend.new(unrecorded: 1)).then { [_1.answer, _1.spend.unrecorded] })
      .to eq(["Paris", 1])
    expect { prediction.missing }.to raise_error(NoMethodError)
  end

  it "refuses an output one of its own readers would hide, wherever it is made" do
    expect { described_class[answer: "a secret", spend: 1] }
      .to raise_error(ArgumentError, /\Aan output named spend would be hidden by DSPyRb::Prediction#spend: name it/)

    expect { described_class.of({ "to_h" => "a secret" }, DSPyRb::Spend.new) }
      .to raise_error(ArgumentError, /\Aan output named to_h would be hidden/)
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
