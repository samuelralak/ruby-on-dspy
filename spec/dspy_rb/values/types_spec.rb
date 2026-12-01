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
    history = DSPyRb::Values::History["messages" => []]
    frozen = described_class.frozen({ "reasoning" => reasoning, "history" => history })

    expect(frozen.values.map(&:class)).to eq(described_class::DSPY_TYPES.values)
    expect(YAML.safe_load(YAML.dump(frozen))).to eq("reasoning" => "Because.", "history" => { "messages" => [] })
  end
end

RSpec.describe DSPyRb::Values::Types, "refusing an input DSPy reserves" do
  it "holds the names DSPy takes from a call, and a ReAct's two more" do
    expect([described_class::RESERVED, described_class::REACT_RESERVED - described_class::RESERVED])
      .to eq([%w[config demos lm signature new_signature], %w[max_iters history]])
  end

  it "refuses each name for its kind, by a Symbol or a String, and takes ReAct's two or another case elsewhere" do
    { "predict" => described_class::RESERVED, "react" => described_class::REACT_RESERVED }.each do |kind, names|
      names.flat_map { [_1, _1.to_sym] }.each do |name|
        expect { described_class.refuse_reserved({ name => 1 }, "Ask#call", kind) }
          .to raise_error(DSPyRb::Error, /\AAsk#call takes no input named #{name}: DSPy reserves that name/)
      end
    end

    expect { described_class.refuse_reserved({ history: 1, "max_iters" => 1, Config: 1 }, "Ask#call", "predict") }
      .not_to raise_error
  end

  it "says where an LM's settings for one call go in place of config: a copy of the LM in force" do
    expect { described_class.refuse_reserved({ config: {} }, "Ask#call") }.to raise_error(
      DSPyRb::Error,
      "Ask#call takes no input named config: DSPy reserves that name for a call's LM settings; for one call, give " \
      "them to a copy of the LM: DSPyRb.context(lm: DSPyRb.lm.copy(temperature: 1.0)) { ... }"
    )
  end
end

RSpec.describe DSPyRb::Values::Types, "refusing a prediction DSPy would move" do
  it "refuses one only of the shape DSPy moves into the call's settings, by Symbol or String keys" do
    [{ type: "content", content: "x" }, { "type" => "content", "content" => "x" }].each do |moved|
      expect { described_class.refuse_reserved({ "prediction" => moved }, "Ask#call") }.to raise_error(
        DSPyRb::Error,
        "Ask#call takes no prediction of type content: DSPy would take it as predicted-outputs settings"
      )
    end

    ["Paris", { "answer" => "Paris" }, { type: "content" }, { type: "text", content: "x" }].each do |kept|
      expect { described_class.refuse_reserved({ prediction: kept }, "Ask#call") }.not_to raise_error
    end
  end
end

RSpec.describe DSPyRb::Values::Types, "refusing text holding DSPy's custom-type markers" do
  it "refuses either marker, in a key or deep in a History, by place alone, and takes any other text" do
    start, finish = described_class::MARKERS
    history = DSPyRb::Values::History["messages" => [{ "body" => "#{start}[]#{finish}" }]]
    refused = "Ask#call's input holds DSPy's custom-type markers, which DSPy reserves for its own types: " \
              "remove the markers from the text"

    [{ body: "#{start}[]" }, { body: "[]#{finish}" }, { "#{start}[]": 1 }, { history: }].each do |marked|
      expect { described_class.refuse_reserved(marked, "Ask#call") }.to raise_error(DSPyRb::Error, refused)
    end

    # Text in UTF-16 is left to Wire::Json, which refuses it plainly.
    taken = { body: "<<not a marker>>", utf16: start.encode("UTF-16LE") }

    expect(described_class.refuse_marked(taken, "Ask#call")).to equal(taken)
  end
end
