# frozen_string_literal: true

RSpec.describe DSPyRb::History do
  it "holds DSPy's messages keyed by Strings, frozen through, as one class under three names" do
    history = described_class[messages: [{ message: "Hi", reply: "Hello" }]]

    expect(history.messages).to eq([{ "message" => "Hi", "reply" => "Hello" }])
    expect([history, history.messages, history.messages.first]).to all(be_frozen)
    expect([DSPyRb::Types::History, DSPyRb::Values::History]).to all(equal(described_class))
  end

  it "refuses messages of no Array, a message of no Hash, and a key given twice, by place alone" do
    expect { described_class[messages: {}] }
      .to raise_error(DSPyRb::Error, "DSPyRb::History takes messages as an Array, not a Hash")

    expect { described_class[messages: ["Hi"]] }
      .to raise_error(DSPyRb::Error, "DSPyRb::History's messages[0] takes values as a Hash, not a String")

    expect { described_class[messages: [{ reply: "a", "reply" => "b" }]] }.to raise_error(
      DSPyRb::Error,
      "DSPyRb::History's messages[0] has :reply and \"reply\", which JSON writes as one key: keep one"
    )
  end

  it "strips each key of spaces as DSPy does, Unicode ones too, and refuses two it would make one" do
    expect(described_class[messages: [{ " reply\u00a0" => "Hi" }]].messages).to eq([{ "reply" => "Hi" }])

    expect { described_class[messages: [{ " reply" => "a", "reply" => "b" }]] }
      .to raise_error(DSPyRb::Error, "DSPyRb::History's messages[0] has two keys DSPy strips to one: keep one")
  end
end
