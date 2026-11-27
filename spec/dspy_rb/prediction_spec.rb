# frozen_string_literal: true

RSpec.describe DSPyRb::Prediction do
  it "is made as DSPy's is, its values read by name" do
    prediction = described_class[answer: "Paris", passages: ["a"]]

    expect(prediction.answer).to eq("Paris")
    expect(prediction.to_h).to eq(answer: "Paris", passages: ["a"])
    expect(prediction.calls).to eq([])
  end

  it "refuses a key it does not have" do
    expect { described_class.new(values: {}, calls: [], extra: 1) }.to raise_error(Dry::Struct::Error, /:extra/)
  end

  it "takes calls in a copy, leaving the values" do
    prediction = described_class[answer: "Paris"]

    expect(prediction.with_calls([]).answer).to eq("Paris")
    expect { prediction.missing }.to raise_error(NoMethodError)
  end
end
