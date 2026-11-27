# frozen_string_literal: true

RSpec.describe DSPyRb::Values::Types do
  it "takes Examples as an Array of DSPyRb::Example, refusing any other by its class alone" do
    examples = [DSPyRb::Example[question: "?"]]

    expect(described_class::Examples[examples]).to equal(examples)

    expect { described_class::Examples[{ question: "a secret" }] }
      .to raise_error(DSPyRb::Error, "examples come as an Array of DSPyRb::Example, not a Hash")

    expect { described_class::Examples[[examples.first, "a secret"]] }
      .to raise_error(DSPyRb::Error, "examples come as an Array of DSPyRb::Example: item 1 is a String")
  end

  it "copies and freezes what JSON carries, keeping any other object as it was given" do
    held = Object.new
    given = [+"text", { "steps" => [+"one"] }, held]
    frozen = described_class.frozen(given)

    expect([frozen, frozen[0], frozen[1], frozen[1]["steps"], frozen[1]["steps"][0]]).to all(be_frozen)
    expect([frozen[2], given.frozen?, given[0].frozen?, held.frozen?]).to eq([held, false, false, false])
  end

  it "refuses a field one of its owner's readers would answer for, by the field's name alone" do
    hidden = "an output named spend would be hidden by DSPyRb::Prediction#spend: name it otherwise"

    expect { described_class.shown({ spend: "a secret" }, DSPyRb::Prediction, "an output") }
      .to raise_error(DSPyRb::Error, hidden)
  end
end
