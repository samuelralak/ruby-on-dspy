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

RSpec.describe DSPyRb::Values::Types, "refusing text holding DSPy's custom-type markers" do
  it "refuses either marker, in a key, its to_s too, or deep in a History, by place alone, and takes any other text" do
    start, finish = described_class::MARKERS
    history = DSPyRb::Values::History[messages: [{ "body" => "#{start}[]#{finish}" }]]
    refused = "Ask#call's input holds DSPy's custom-type markers, which DSPy reserves for its own types: " \
              "remove the markers from the text"

    # A key the wire writes by its to_s, as a record named by its text would be.
    named = { Object.new.tap { |key| key.define_singleton_method(:to_s) { "#{start}[]" } } => 1 }

    [{ body: "#{start}[]" }, { body: "[]#{finish}" }, { "#{start}[]": 1 }, { history: }, { named: }].each do |marked|
      expect { described_class.refuse_marked(marked, "Ask#call's input") }.to raise_error(DSPyRb::Error, refused)
    end

    # Text in UTF-16 is left to Wire::Json, which refuses it plainly.
    taken = { body: "<<not a marker>>", utf16: start.encode("UTF-16LE") }

    expect(described_class.refuse_marked(taken, "Ask#call")).to equal(taken)
  end
end
