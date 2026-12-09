# frozen_string_literal: true

require "yaml"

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

RSpec.describe DSPyRb::Values::Types, "asking a reader with ?" do
  it "refuses a field asked by its name with ? when its owner answers that name, whatever the owner" do
    hidden = "a field named frozen would be hidden by DSPyRb::Example#frozen?: name it otherwise"

    expect { described_class.shown({ frozen: nil }, DSPyRb::Example, "a field", asked: [:frozen]) }
      .to raise_error(DSPyRb::Error, hidden)

    expect(described_class.shown({ frozen: nil }, DSPyRb::Example, "a field")).to eq(frozen: nil)
  end
end

RSpec.describe DSPyRb::Values::Types, "holding DSPy's own types" do
  it "keeps them through its copies, and gives YAML them as plain text and a plain Hash" do
    reasoning = DSPyRb::Values::Reasoning.new("Because.")
    history = DSPyRb::Values::History[messages: []]
    frozen = described_class.frozen({ "reasoning" => reasoning, "history" => history })

    expect(frozen.values.map(&:class)).to eq(described_class::DSPY_TYPES.values_at("Reasoning", "History"))
    expect(YAML.safe_load(YAML.dump(frozen))).to eq("reasoning" => "Because.", "history" => { "messages" => [] })
  end
end

RSpec.describe DSPyRb::Values::Types, "carrying DSPy's media types" do
  it "carries each as its fields, where typed names it, and holds it again from them, frozen" do
    inputs = { photos: [DSPyRb::Values::Image.new(url: "https://example.com/a.png")] }
    typed = described_class.typed(inputs)
    carried = described_class.carried(inputs)

    expect([carried, typed.map(&:to_h)])
      .to eq([{ photos: [{ "url" => "https://example.com/a.png" }] }, [{ path: ["photos", 0], type: "Image" }]])
    expect(described_class.retyped(carried, typed)).to match(eq(inputs).and(include(photos: [be_frozen])))
  end

  it "names those a History or a Prediction holds before it, so each is held again from the inside out" do
    found = DSPyRb::Prediction[photo: DSPyRb::Values::Image.new(url: "https://example.com/a.png")]
    given = { history: DSPyRb::History[messages: [{ found: }]] }
    typed = described_class.typed(given)
    place = ["history", "messages", 0, "found"]

    expect(typed.map(&:path)).to eq([[*place, "photo"], place, ["history"]])
    expect(described_class.retyped(described_class.carried(given), typed)).to eq(given)
  end
end

RSpec.describe DSPyRb::Values::Types, "carrying records" do
  let(:contact) do
    Support::Records::Contact.new(urgency: "high", stars: 4, name: "Ana", addresses: [{ city: "Austin" }])
  end

  it "marks each by its Ruby class's name, the records it holds first, and carries its fields in declared order" do
    given = { "contact" => contact }

    expect(described_class.typed(given).map(&:to_h)).to eq(
      [
        { path: ["contact", "addresses", 0], type: "Record", ruby: "Support::Records::Address" },
        { path: ["contact"], type: "Record", ruby: "Support::Records::Contact" }
      ]
    )
    expect(JSON.generate(described_class.carried(given))).to eq(
      '{"contact":{"name":"Ana","email":null,"stars":4.0,"addresses":[{"city":"Austin","zip":"00000"}],' \
      '"urgency":"high"}}'
    )
    expect(YAML.safe_load(contact.to_yaml)["addresses"]).to eq([{ "city" => "Austin", "zip" => "00000" }])
  end

  it "holds each again from its marks, unfrozen, and a copy frozen through where the gem freezes a value" do
    carried = JSON.parse(JSON.generate(described_class.carried([contact])))
    held = described_class.retyped(carried, described_class.typed([contact]))
    frozen = described_class.frozen(held.first)

    expect([held, held.first.frozen?]).to eq([[contact], false])
    expect([frozen.frozen?, frozen.addresses.frozen?, frozen.addresses.first.city.frozen?]).to all(be(true))
    expect([frozen == contact, contact.addresses.frozen?]).to eq([true, false])
  end
end

RSpec.describe DSPyRb::Values::Types, "holding a record again" do
  it "refuses a record's mark that names no class" do
    expect { described_class.retyped({}, [DSPyRb::Wire::Typed.new(path: [], type: "Record")]) }
      .to raise_error(DSPyRb::Error, /class is gone/)
  end
end
