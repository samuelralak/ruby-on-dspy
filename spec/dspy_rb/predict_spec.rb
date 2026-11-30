# frozen_string_literal: true

RSpec.describe DSPyRb::Predict, "as it is made" do
  it "takes a signature's string form, and its instructions raw" do
    expect(described_class["question -> answer", instructions: "Answer.\n"].instruction).to eq("Answer.\n")
  end

  it "uses the signature's own instructions when none are given" do
    signature = Class.new(DSPyRb::Signature) do
      instructions "Classify the ticket."
      input :ticket
      output :category
    end

    expect(described_class[signature].instruction).to eq("Classify the ticket.")
  end

  it "is made by new from the description Python builds it from" do
    predictor = described_class.new(DSPyRb::Wire::Predictor.new(kind: "predict", fields: [], instructions: "Raw."))

    expect(predictor.given_instruction).to eq("Raw.")
    expect(described_class["q -> a"]).not_to be_a(Dry::Struct)
  end
end

RSpec.describe DSPyRb::Predict, "given what it cannot take" do
  it "refuses a misspelled option or an extra argument rather than dropping it" do
    expect { described_class["q -> a", instruction: "x"] }.to raise_error(ArgumentError, /:instruction/)
    expect { described_class["q -> a", "x"] }.to raise_error(ArgumentError)

    expect { described_class["q -> a", instructions: 42] }
      .to raise_error(DSPyRb::Error, "DSPyRb::Predict cannot take instructions as given")
  end
end

RSpec.describe DSPyRb::Predict, "given a signature it cannot take" do
  it "refuses what is no signature, or a string form of no field DSPy takes, naming the builder given it" do
    expect { described_class[Object] }.to raise_error(
      DSPyRb::Error,
      "DSPyRb::Predict takes a signature as a DSPyRb::Signature class or its string form, not a Class"
    )

    expect { DSPyRb::ReAct["question", tools: []] }
      .to raise_error(DSPyRb::Error, /\ADSPyRb::ReAct takes a signature's string form as "inputs -> outputs"/)

    expect { DSPyRb::ChainOfThought["a, a -> b"] }
      .to raise_error(DSPyRb::Error, "DSPyRb::ChainOfThought takes no second field named a")
  end
end

RSpec.describe DSPyRb::Predict, "copied or made by new wrongly" do
  it "refuses instructions of no text in a copy, naming the call" do
    expect { described_class["q -> a"].with_instructions(5) }
      .to raise_error(DSPyRb::Error, "DSPyRb::Predict#with_instructions cannot take instructions as given")
  end

  it "refuses to be made by new from a signature, which only its builder takes" do
    expect { described_class.new("q -> a") }.to raise_error(
      DSPyRb::Error,
      "DSPyRb::Predict.new takes the description Python builds it from: make one with DSPyRb::Predict[signature]"
    )
  end
end

RSpec.describe DSPyRb::Predict, "of another kind, made by new from a signature" do
  it "is refused naming its own class and builder" do
    refused = "takes the description Python builds it from: make one with"

    expect { DSPyRb::ChainOfThought.new("q -> a") }
      .to raise_error(DSPyRb::Error, "DSPyRb::ChainOfThought.new #{refused} DSPyRb::ChainOfThought[signature]")

    expect { DSPyRb::ReAct.new("q -> a", tools: []) }
      .to raise_error(DSPyRb::Error, "DSPyRb::ReAct.new #{refused} DSPyRb::ReAct[signature, tools:]")
  end

  it "is refused, for a ReAct given no tools, naming its builder" do
    predictor = DSPyRb::ReAct["q -> a", tools: []].predictor

    expect { DSPyRb::ReAct.new(predictor) }
      .to raise_error(DSPyRb::Error, "DSPyRb::ReAct.new needs tools: make one with DSPyRb::ReAct[signature, tools:]")
  end

  it "has no class method of its own for the builder those refusals advise, which DSPy has not" do
    kinds = [described_class, DSPyRb::ChainOfThought, DSPyRb::ReAct]

    expect(kinds.map { _1.respond_to?(:builder) }).to eq([false, false, false])
  end
end

RSpec.describe DSPyRb::Predict, "copied and checked" do
  it "copies itself with new instructions, keeping the rest" do
    predictor = DSPyRb::ChainOfThought["q -> a", reasoning: :written]
    copy = predictor.with_instructions("New.")

    expect(copy).to be_a(DSPyRb::ChainOfThought)
    expect([copy.instruction, copy.reasoning]).to eq(["New.", :written])
    expect(predictor.given_instruction).to be_nil
  end

  it "refuses a reasoning DSPy has no form for, or a misspelled option" do
    expect { DSPyRb::ChainOfThought["q -> a", reasoning: :spoken] }
      .to raise_error(DSPyRb::Error, "DSPyRb::ChainOfThought takes reasoning: :written, or none")

    expect { DSPyRb::ChainOfThought["q -> a", reason: :written] }.to raise_error(ArgumentError, /reason/)
  end

  it "names the missing LM before it starts any Python" do
    DSPyRb::Runtime::Registry.shutdown

    expect { described_class["question -> answer"].call(question: "?") }.to raise_error(DSPyRb::Error, /no LM/)
    expect(DSPyRb::Runtime::Registry.instance_variable_get(:@current)).to be_nil
  end
end

RSpec.describe DSPyRb::Predict, "on a host" do
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  it "sends its fields in order, and its instructions raw only when given" do
    described_class["question -> answer"].call(question: "?")
    described_class["question -> answer", instructions: "  Raw.\n"].call(question: "?")

    fields = [{ name: "question", role: "input" }, { name: "answer", role: "output" }]

    expect(Support.calls_asked(completing).map { _1[:predictor] }).to eq(
      [{ kind: "predict", fields: }, { kind: "predict", fields:, instructions: "  Raw.\n" }]
    )
  end

  it "reads DSPy's default back when given none" do
    expect(described_class["question -> answer"].instruction).to eq("Described by the host.")
  end

  it "gives its outputs and the model calls it made" do
    prediction = described_class["question -> answer"].call(question: "?")

    expect([prediction.answer, prediction.spend.calls.size]).to eq(["ok", 1])
  end
end

RSpec.describe DSPyRb::Predict, "naming its instruction" do
  it "calls the text given here or in its signature, else nil, its given_instruction, and has no other reader" do
    signature = Class.new(DSPyRb::Signature) do
      instructions "From the signature."
      input :question
      output :answer
    end

    given = [
      described_class["q -> a"],
      described_class[signature],
      DSPyRb::ChainOfThought["q -> a", instructions: "Here."]
    ]

    expect(given.map(&:given_instruction)).to eq([nil, "From the signature.", "Here."])
    expect(given).to all(satisfy { !_1.respond_to?(:instructions) })
  end
end

RSpec.describe DSPyRb::Predict, "given model calls Python could not record" do
  let(:predictor) { described_class["question -> answer"] }

  let(:host) do
    Support::Host.new(
      lambda do |request|
        reply = Support::PlayedHosts.reply(request)

        request[:kind] == "call" ? reply.merge(unrecorded: 2) : reply
      end
    )
  end

  around { |example| played(host, example) }

  it "counts them on its prediction, and on a failure" do
    expect(predictor.call(question: "?").spend.unrecorded).to eq(2)
    expect { predictor.call(question: "fail") }.to raise_error(DSPyRb::LMRateLimitError) { expect(_1.spend.unrecorded).to eq(2) }
  end

  it "sums them over a program's calls, and counts none where all were recorded" do
    expect(Support::Programs::Nested.new.call(question: "?").spend.unrecorded).to eq(4)
    expect(DSPyRb::Prediction[answer: "Paris"].spend.unrecorded).to eq(0)
  end
end

RSpec.describe DSPyRb::Predict, "compiled" do
  it "is not, until a copy is marked, which keeps the rest and leaves the predictor as it was" do
    predictor = DSPyRb::ChainOfThought["question -> answer", instructions: "Answer."]
    copy = predictor.with_compiled(true)

    expect([predictor.compiled?, copy.compiled?, copy.class, copy.given_instruction])
      .to eq([false, true, DSPyRb::ChainOfThought, "Answer."])
  end

  it "refuses a mark that is no Boolean, naming the call" do
    expect { described_class["q -> a"].with_compiled("yes") }
      .to raise_error(DSPyRb::Error, "DSPyRb::Predict#with_compiled cannot take compiled as given")
  end
end

RSpec.describe DSPyRb::Predict, "given demos" do
  let(:demo) { DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question) }

  it "holds them, given as it is made or in a copy, which leaves it as it was" do
    predictor = described_class["question -> answer", demos: [demo]]
    copy = DSPyRb::ChainOfThought["question -> answer", reasoning: :written].with_demos([demo, demo.copy(answer: "5")])

    expect(predictor.demos).to eq([demo])
    expect(predictor.demos.first.input_keys).to eq([:question])
    expect([copy.demos.map(&:answer), copy.reasoning]).to eq([%w[4 5], :written])
    expect([described_class["question -> answer"].demos, predictor.with_demos([]).demos]).to eq([[], []])
  end

  it "refuses demos that are not Examples, naming where, however the predictor is made" do
    wire = DSPyRb::Wire::Predictor.new(kind: "predict", fields: [])

    expect { described_class["question -> answer", demos: [demo, { question: "a secret" }]] }
      .to raise_error(DSPyRb::Error, "examples come as an Array of DSPyRb::Example: item 1 is a Hash")

    expect { described_class["question -> answer", demos: demo] }
      .to raise_error(DSPyRb::Error, "examples come as an Array of DSPyRb::Example, not a DSPyRb::Values::Example")

    expect { described_class.new(wire).with_demos([1]) }.to raise_error(DSPyRb::Error, /item 0 is an Integer/)
  end
end

RSpec.describe DSPyRb::Predict, "given demos, on a host" do
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  it "sends each demo with its fields in order and its input keys, and none when it has none" do
    demo = DSPyRb::Example[question: "Capital of Peru?", answer: "Lima", dspy_split: "train"].with_inputs(:question)

    described_class["question -> answer", demos: [demo, DSPyRb::Example[answer: "Rome"]]].call(question: "?")
    described_class["question -> answer"].call(question: "?")

    expect(Support.calls_asked(completing).map { _1[:predictor][:demos] }).to eq(
      [
        [
          { record: { question: "Capital of Peru?", answer: "Lima", dspy_split: "train" }, input_keys: ["question"] },
          { record: { answer: "Rome" } }
        ],
        nil
      ]
    )
  end
end
