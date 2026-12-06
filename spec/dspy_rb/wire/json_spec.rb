# frozen_string_literal: true

RSpec.describe DSPyRb::Wire::Json, ".values" do
  it "keeps top-level keys as Symbols and turns nested keys into Strings" do
    values = described_class.values("question" => "q", passages: [{ title: "t", "score" => 1.5 }, nil, true])

    expect(values).to eq(question: "q", passages: [{ "title" => "t", "score" => 1.5 }, nil, true])
  end

  it "refuses binary text, naming the field" do
    expect { described_class.values(passages: ["ok", "\xFF".b]) }
      .to raise_error(DSPyRb::Error, "passages[1] is not text in UTF-8 (ASCII-8BIT)")
  end

  it "refuses text that is not valid UTF-8, naming the field" do
    expect { described_class.values(note: { body: "a\xFFb" }) }
      .to raise_error(DSPyRb::Error, "note.body is not text in UTF-8 (UTF-8)")
  end

  it "refuses a float JSON cannot carry" do
    expect { described_class.values(score: Float::NAN) }
      .to raise_error(DSPyRb::Error, "score is NaN, which JSON cannot carry")
  end

  it "refuses two keys JSON writes the same, nested or at the top, rather than drop one" do
    expect { described_class.values(note: { a: 1, "a" => 2 }) }
      .to raise_error(DSPyRb::Error, 'note has :a and "a", which JSON writes as one key: keep one')

    expect { described_class.values(a: 1, "a" => 2) }.to raise_error(DSPyRb::Error, /\Aa Hash has :a and "a"/)
  end

  it "refuses a value of another class" do
    expect { described_class.values(when: Time.at(0)) }
      .to raise_error(DSPyRb::Error, "when is a Time, which JSON cannot carry")
  end
end

RSpec.describe DSPyRb::Wire::Json, "given a key not in UTF-8" do
  it "refuses it, nested or as a name, as it refuses such text" do
    expect { described_class.value({ "\xFF".b => 1 }, "note") }
      .to raise_error(DSPyRb::Error, "note's key is not text in UTF-8 (ASCII-8BIT)")

    expect { described_class.keyed("\xFF".b => 1) }
      .to raise_error(DSPyRb::Error, "a name is not text in UTF-8 (ASCII-8BIT)")
  end
end
