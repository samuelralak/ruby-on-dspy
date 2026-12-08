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

RSpec.describe DSPyRb::Predict, "given text holding DSPy's custom-type markers" do
  let(:marked) { "<<CUSTOM-TYPE-START-IDENTIFIER>>[]<<CUSTOM-TYPE-END-IDENTIFIER>>" }

  it "refuses it in a call's input before anything is sent, and in its instructions or a tool's, by place alone" do
    tool = Class.new(Support::Programs::Lookup) { tool_name "lookup" }

    tool.desc(marked)

    expect { described_class["question -> answer"].call(question: marked) }
      .to raise_error(DSPyRb::Error, /\ADSPyRb::Predict#call's input holds DSPy's custom-type markers/)

    expect { described_class["question -> answer", instructions: marked] }
      .to raise_error(DSPyRb::Error, /\Aa DSPyRb::Predict holds DSPy's custom-type markers/)

    expect { DSPyRb::ReAct["question -> answer", tools: [tool.new]] }
      .to raise_error(DSPyRb::Error, /\Aa DSPyRb::ReAct holds DSPy's custom-type markers/)
  end

  it "refuses it in an output's criteria or instructions, which DSPy sends the model too" do
    expect { described_class[Support::Programs::Triage].with_criteria(:urgent, { "true" => marked }) }
      .to raise_error(DSPyRb::Error, /\Aa DSPyRb::Predict holds DSPy's custom-type markers/)

    expect { DSPyRb::ChainOfThought[Support::Programs::Triage].with_fields(category: { instructions: marked }) }
      .to raise_error(DSPyRb::Error, /\Aa DSPyRb::ChainOfThought holds DSPy's custom-type markers/)
  end
end

RSpec.describe DSPyRb::Predict, "given a declared type holding DSPy's custom-type markers" do
  let(:marked) { "<<CUSTOM-TYPE-START-IDENTIFIER>>[]<<CUSTOM-TYPE-END-IDENTIFIER>>" }

  it "refuses it in a declaration's text or a Literal's label, wherever the type sits, by place alone" do
    types = [
      DSPyRb::Types::Noul[true => marked],
      DSPyRb::Types::List[DSPyRb::Types::Score["Minor", { "what" => marked }]],
      DSPyRb::Types::Choice[marked => "Picked"],
      DSPyRb::Types::Optional[DSPyRb::Types::Literal[marked]]
    ]

    refused = types.map do |type|
      described_class[Class.new(DSPyRb::Signature) { output(:pick, type) }]
    rescue DSPyRb::Error => e
      e.message
    end

    expect(refused).to all(start_with("a DSPyRb::Predict holds DSPy's custom-type markers"))
  end
end

RSpec.describe DSPyRb::Predict, "described by hand with a field the gem doesn't write", :one_python do
  def refused(field)
    described = DSPyRb::Wire::Predictor.new(kind: "predict", fields: [{ name: "question", role: "input" }, field])

    described_class.new(described).call(question: "?")
  rescue DSPyRb::Refused => e
    e.message
  end

  it "is refused before DSPy reads it, naming the field alone, never its text" do
    script({ fields: { answer: "Paris" } })

    expect(refused({ name: "answer", role: "output", type: "list[not_a_gem_type]" }))
      .to eq("the field answer has a name or type ruby-on-dspy doesn't write")
    expect(recorded).to eq([])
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

  it "takes only an LM as lm, refused naming its class, and its description's LM from that lm alone" do
    described = described_class["q -> a"].predictor.new(lm: DSPyRb::LM["openai/m"].description)

    expect { described_class.new(described, lm: "openai/m") }
      .to raise_error(DSPyRb::Error, "DSPyRb::Predict cannot take lm as given")

    expect(described_class.new(described).predictor.lm).to be_nil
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

    expect(Support.calls_asked(completing).map { _1[:program] }).to eq(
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

RSpec.describe DSPyRb::Predict, "its public methods" do
  it "are DSPy's API alone, how it is marked compiled kept to the gem" do
    expect(described_class.public_instance_methods - Object.public_instance_methods).to match_array(
      %i[
        predictor
        call
        lm
        with_lm
        with_instructions
        with_demos
        with_fields
        with_criteria
        demos
        fields
        given_instruction
        instruction
        component_name
        compiled?
        save
        load
        dump_state
        load_state
        detailed_results
      ]
    )
  end
end

RSpec.describe DSPyRb::Predict, "loading DSPy's state", :one_python do
  include Support::Programs

  it "gives a copy of its own kind holding the state saved, its mark kept, and is left as it was" do
    demo = DSPyRb::Example[question: "What is 2+2?", answer: "4"]
    plain = DSPyRb::ChainOfThought["question -> answer"]

    loaded = Dir.mktmpdir do |folder|
      path = Pathname(folder).join("predictor.json")

      DSPyRb::ChainOfThought["question -> answer", instructions: "Answer.", demos: [demo]].save(path)
      [plain.load(path), compiled(plain).load(path)]
    end

    expect(loaded.map { [_1.class, _1.given_instruction, _1.demos, _1.compiled?] })
      .to eq([[DSPyRb::ChainOfThought, "Answer.", [demo], false], [DSPyRb::ChainOfThought, "Answer.", [demo], true]])
    expect([plain.given_instruction, plain.demos]).to eq([nil, []])
  end

  it "holds again an image a save wrote, in a field its signature lacks too, and refuses markers in a sentence" do
    photo = DSPyRb::Values::Image.new(url: "https://example.com/a.png")
    demos = [DSPyRb::Example[photo:, answer: "A mug.", other: photo]]
    viewing = DSPyRb::Predict[Support::Programs::Looking]

    Dir.mktmpdir do |folder|
      path = File.join(folder, "viewing.json")

      DSPyRb::Predict[Support::Programs::Looking, demos:].save(path)

      expect(viewing.load(path).demos).to eq(demos)

      File.write(path, File.read(path).sub('"photo": "', '"photo": "See '))

      expect { viewing.load(path) }.to raise_error(DSPyRb::Error, /\Aan example holds DSPy's custom-type markers/)
    end
  end
end

RSpec.describe DSPyRb::Predict, "asked for several candidates", :one_python do
  it "keeps each, as DSPy's Completions orders them, its first the outputs; asked for one, the one" do
    answers = [{ answer: "Paris" }, { answer: "paris." }, { answer: "Rome" }]
    asked = ->(lm) { DSPyRb.context(lm:) { described_class["question -> answer"].call(question: "Capital?") } }
    several = asked[DSPyRb::DummyLM[answers].copy(n: 3)]

    expect([several.answer, several.completions.map(&:answer)]).to eq(["Paris", %w[Paris paris. Rome]])
    expect(asked[DSPyRb::DummyLM[answers]].completions.map(&:to_h)).to eq([{ answer: "Paris" }])
  end
end

RSpec.describe DSPyRb::Predict, "saving and loading beside Python's DSPy", :one_python do
  it "saves a file Python's DSPy loads and saves again byte for byte, and loads the file Python saved" do
    saved = DSPyRb::ChainOfThought["question -> answer", instructions: "Answer.", demos: [DSPyRb::Example[q: "2+2?"]]]

    Dir.mktmpdir do |folder|
      ruby, python = %w[ruby python].map { File.join(folder, "#{_1}.json") }

      saved.save(ruby)

      read = Support.python_json(<<~PYTHON)
        import dspy, json
        program = dspy.ChainOfThought("question -> answer")
        program.load(#{ruby.to_json})
        program.save(#{python.to_json})
        print(json.dumps([program.predict.signature.instructions, program.predict.demos]))
      PYTHON

      expect(read).to eq(["Answer.", [{ "q" => "2+2?" }]])
      expect(File.read(python)).to eq(File.read(ruby))
      expect(DSPyRb::ChainOfThought["question -> answer"].load(python).demos).to eq(saved.demos)
    end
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

    expect(Support.calls_asked(completing).map { _1[:program][:demos] }).to eq(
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

RSpec.describe DSPyRb::Predict, "given decision settings" do
  let(:triage) { described_class[Support::Programs::Triage] }

  it "holds them in a copy, each output's whole, criteria set beside the rest, and leaves itself as it was" do
    criteria = { "true" => "The site is down.", "false" => nil }
    tuned = triage.with_fields(urgent: { threshold: 0.9 }, category: { instructions: "Which team?" })
                  .with_fields(urgent: { threshold: 0.8 })
                  .with_criteria(:urgent, criteria)

    expect(tuned.fields).to eq(
      urgent: { "threshold" => 0.8, "criteria" => criteria },
      category: { "instructions" => "Which team?" }
    )
    expect(triage.fields).to eq({})
  end

  it "drops an output's settings given nil, its description then as it was made" do
    tuned = triage.with_fields(urgent: { threshold: 0.8 }, category: { weights: { bug: 2.0 } })

    expect(tuned.with_fields(urgent: nil).fields.keys).to eq([:category])
    expect(tuned.with_fields(urgent: nil, "category" => nil).predictor).to eq(triage.predictor)
  end
end

RSpec.describe DSPyRb::Predict, "given decision settings it cannot hold" do
  let(:tuned) { described_class[Support::Programs::Triage].with_fields(urgent: { threshold: 0.8 }) }

  it "raises FrozenError for a change in place, as DSPy's own code writes it" do
    expect { tuned.fields[:urgent] = { threshold: 0.9 } }.to raise_error(FrozenError)
    expect { tuned.fields[:urgent]["threshold"] = 0.9 }.to raise_error(FrozenError)
  end

  it "refuses only what JSON cannot carry, naming the call, and leaves DSPy's own checks to DSPy" do
    expect { tuned.with_fields(urgent: { threshold: Float::NAN }) }
      .to raise_error(DSPyRb::Error, "DSPyRb::Predict#with_fields's urgent.threshold is NaN, which JSON cannot carry")

    expect(tuned.with_fields(urgent: { threshold: 1.5 }).fields).to eq(urgent: { "threshold" => 1.5 })

    expect { tuned.with_criteria(5, {}) }
      .to raise_error(DSPyRb::Error, /#with_criteria takes a name as a String or a Symbol, not an Integer\z/)
  end
end

RSpec.describe DSPyRb::Predict, "given decision settings, on a host" do
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  it "sends them with its description, and none once each is dropped" do
    tuned = described_class["question -> answer"].with_fields(answer: { instructions: "Is it?" })

    tuned.call(question: "?")
    tuned.with_fields(answer: nil).call(question: "?")

    expect(Support.calls_asked(completing).map { _1[:program][:decisions] })
      .to eq([{ answer: { instructions: "Is it?" } }, nil])
  end
end

RSpec.describe DSPyRb::Predict, "deciding", :one_python do
  let(:triage) { described_class[Support::Programs::Triage] }

  let(:category) { { instructions: "Which team owns it?" } }

  def decided(predictor, **answer)
    evidence = { urgent: { noul: 0.72 }, category: { probabilities: { billing: 0.3, bug: 0.7 }, confidence: 0.6 } }

    DSPyRb.context(lm: DSPyRb::DummyLM[{ "The site is down." => { **answer, **evidence } }]) do
      predictor.call(ticket: "The site is down.").to_h
    end
  end

  it "reads each output from the model's evidence by its settings, as DSPy decodes it" do
    weighed = { **category, weights: { billing: 3.0 } }

    expect(decided(triage.with_fields(urgent: { threshold: 0.8 }, category:))).to eq(urgent: false, category: "bug")
    expect(decided(triage.with_fields(urgent: { threshold: 0.7 }, category: weighed)))
      .to eq(urgent: true, category: "billing")
  end

  it "decides beside a ChainOfThought's reasoning" do
    thinking = DSPyRb::ChainOfThought[Support::Programs::Triage].with_fields(urgent: { threshold: 0.5 }, category:)

    expect(decided(thinking, plan: "Nobody can pay."))
      .to eq(reasoning: "Nobody can pay.", urgent: true, category: "bug")
  end

  it "raises DSPy's own error for settings DSPy refuses" do
    expect { decided(triage.with_fields(urgent: { threshold: 1.5 })) }
      .to raise_error(DSPyRb::DSPyError, "ValueError: Threshold for 'urgent' must be in [0, 1].")

    expect { decided(triage.with_fields(category: { weights: { billing: 1.0 } })) }
      .to raise_error(DSPyRb::DSPyError, /\AValueError: Decision output 'category' requires an OutputField/)
  end
end

RSpec.describe DSPyRb::Predict, "keeping its decision settings", :one_python do
  let(:triage) { described_class[Support::Programs::Triage] }

  it "saves them as DSPy does and loads them whole, a file holding none dropping those held" do
    tuned = triage.with_fields(urgent: { threshold: 0.8 }).with_criteria(:urgent, { "true" => "The site is down." })

    Dir.mktmpdir do |folder|
      path = File.join(folder, "triage.json")

      tuned.save(path)

      expect(JSON.parse(File.read(path))["fields"]).to eq("urgent" => tuned.fields[:urgent])
      expect(triage.load(path).fields).to eq(tuned.fields)

      triage.save(path)

      expect(tuned.load(path).fields).to eq({})
    end
  end

  it "keeps them through a compile that leaves them alone" do
    trainset = [DSPyRb::Example[ticket: "The site is down.", urgent: true, category: "bug"].with_inputs(:ticket)]
    tuned = triage.with_fields(urgent: { threshold: 0.8 })

    expect(DSPyRb::LabeledFewShot[k: 1].compile(tuned, trainset:).fields).to eq(tuned.fields)
  end
end

RSpec.describe DSPyRb::Predict, "given an input DSPy reserves", :one_python do
  it "refuses it at the call, named by a Symbol or a String, on either kind, sending nothing" do
    script({ fields: { reasoning: "It is.", answer: "Paris" } })

    [described_class, DSPyRb::ChainOfThought].product([:demos, "demos", "lm"]) do |kind, name|
      expect { kind["question -> answer"].call(question: "?", name => {}) }
        .to raise_error(DSPyRb::Error, "#{kind.name}#call takes no input named #{name}: DSPy reserves that name")
    end

    judge = described_class["question, prediction -> verdict"]

    expect { judge.call(question: "?", prediction: { type: "content", content: "Paris" }) }
      .to raise_error(DSPyRb::Error, /\ADSPyRb::Predict#call takes no prediction of type content: DSPy would take/)

    expect(recorded).to eq([])
  end
end

RSpec.describe DSPyRb::Predict, "given an input DSPy reserves only elsewhere", :one_python do
  it "sends a judge's prediction as text or as a Types::Dict, inputs like any other" do
    script({ fields: { verdict: "yes" } })

    typed = Class.new(DSPyRb::Signature) do
      input :question
      input :prediction, DSPyRb::Types::Dict[String, String]
      output :verdict
    end

    text = described_class["question, prediction -> verdict"].call(question: "?", prediction: "Paris")
    dict = described_class[typed].call(question: "?", prediction: { "answer" => "Paris" })

    expect([text.verdict, dict.verdict, recorded.size]).to eq(["yes", "yes", 2])
  end

  it "sends an input named as only ReAct reserves, as DSPy's own History input is named" do
    script({ fields: { answer: "Paris" } })

    described_class["question, history, max_iters -> answer"].call(question: "?", history: "Earlier.", max_iters: "2")

    expect(JSON.parse(recorded.last["body"])["messages"].last["content"]).to include("Earlier.")
  end
end

RSpec.describe DSPyRb::Predict, "given media", :one_python do
  it "records each part as DSPy's display shows it, in its place, with no base64" do
    script({ fields: { answer: "A red square." } })

    photo = DSPyRb::Image.from_path(File.join(Support::ROOT, "spec", "fixtures", "media", "photo.png"))
    shown = described_class[Support::Programs::Looking].call(photo:).spend.calls.last.messages.map(&:text).join

    expect(shown).to include("[[ ## photo ## ]]\n<image image/png: base64 (100 chars)>")
    expect(shown).to exclude(photo.url.split(",").last)
  end
end

RSpec.describe DSPyRb::Predict, "given a History", :one_python do
  let(:lm) { DSPyRb::DummyLM[[{ reply: "Friday." }]] }

  let(:replying) { described_class[Support::Programs::Conversation] }

  it "sends its turns as DSPy's: the earlier reply the assistant's, the new message the user's" do
    thread = DSPyRb::History[messages: [{ message: "Where is my order?", reply: "It ships today." }]]

    sent = DSPyRb.context(lm:) { replying.call(message: "Which day?", thread:) }.spend.calls.last.messages[0...-1]

    expect(sent.map(&:role)).to eq(%w[system user assistant user])
    expect(sent.last(2).map(&:text)).to match([include("It ships today."), include("Which day?")])
  end

  it "refuses a key that names no field at the call, before it is sent" do
    thread = DSPyRb::History[messages: [{ message: "Where is my order?", answer: "It ships today." }]]

    expect { DSPyRb.context(lm:) { replying.call(message: "Which day?", thread:) } }
      .to raise_error(DSPyRb::Error, /\ADSPyRb::Predict#call's input thread.messages\[0\] has the key answer, /)
  end
end

RSpec.shared_context "with a model's evidence on each declared type" do
  let(:triage) { DSPyRb::Predict[Support::Programs::Decided] }

  # Urgent likely, severity between Major and Critical, category leaning technical.
  let(:evidence) do
    {
      urgent: { noul: 0.72 },
      severity: { probabilities: { "0": 0.2, "1": 0.3, "2": 0.5 }, confidence: 0.5 },
      category: { probabilities: { billing: 0.3, technical: 0.7 }, confidence: 0.6 }
    }
  end

  def decided(predictor)
    DSPyRb.context(lm: DSPyRb::DummyLM[[evidence]]) { predictor.call(ticket: "The site is down.") }
  end

  # Urgent's answer, severity's level and the category picked.
  def read(result)
    [result.urgent?, result[:severity].level, result[:category].value]
  end
end

RSpec.describe DSPyRb::Predict, "deciding by declared types", :one_python do
  include_context "with a model's evidence on each declared type"

  it "gives each as DSPy decodes it, and decides again by the thresholds, cuts and weights given with_fields" do
    fitted = triage.with_fields(
      urgent: { threshold: 0.8 },
      severity: { cuts: [0.5, 1.3] },
      category: { weights: { "billing" => 8.0 } }
    )

    expect([read(decided(triage)), read(decided(fitted))]).to eq([[true, 1, "technical"], [false, 2, "billing"]])
  end

  it "shows the model criteria given with_criteria in place of those declared" do
    sent = decided(triage.with_criteria(:urgent, { "true" => "Nobody can work." })).spend.calls.last.messages.first

    expect(['"true": "Nobody can work."', '"true": "Blocked"'].map { sent.text.include?(_1) }).to eq([true, false])
  end
end

RSpec.describe DSPyRb::Predict, "given a declaration's text", :one_python do
  include_context "with a model's evidence on each declared type"

  it "sends a declaration's text as written, and takes a Literal label holding an arrow" do
    texts = ['Say "no" -> close it', "this"]

    signature = Class.new(DSPyRb::Signature) do
      input :ticket
      output :urgent, DSPyRb::Types::Noul[true => texts.first, false => texts.last], desc: "Blocked?"
      output :step, DSPyRb::Types::Literal["escalate -> on-call", "reply"]
    end

    evidence.replace(urgent: { noul: 0.4 }, step: "escalate -> on-call")
    result = decided(described_class[signature])

    expect([result.urgent?, result.step]).to eq([false, "escalate -> on-call"])
    expect(result.spend.calls.last.messages.first.text).to include(*texts.map { JSON.generate(_1) })
  end

  it "raises DSPy's own error at the call for a declaration DSPy refuses" do
    single = Class.new(DSPyRb::Signature) { output :severity, DSPyRb::Types::Score["Only"], desc: "How bad?" }

    expect { decided(described_class[single]) }
      .to raise_error(DSPyRb::DSPyError, /\AValueError: Score requires at least two ordered level descriptions/)
  end
end

RSpec.describe DSPyRb::Predict, "deciding by declared types, as DSPy 3.5.0 saved it", :one_python do
  include_context "with a model's evidence on each declared type"

  # Kept as 3.5.0 wrote it, its text DSPy's (LICENSE-DSPy), so a later DSPy that can't read it fails here.
  let(:saved) { File.join(Support::ROOT, "spec", "fixtures", "saved", "3.5.0", "decided_triage.json") }

  it "loads whole, its demo's decisions as DSPy holds a loaded demo's, and decides by its fitted settings" do
    loaded = triage.load(saved)
    criteria = ["Cosmetic", { "what" => "Slow", "examples" => ["Pages take a minute"] }, "Down"]

    expect(loaded.fields[:severity]).to eq("cuts" => [0.5, 1.3], "criteria" => criteria)
    expect(loaded.demos.first[:urgent]).to eq("confidence" => 0.9, "value" => false, "probability" => 0.05)
    expect([read(decided(loaded)), read(decided(triage))]).to eq([[false, 2, "billing"], [true, 1, "technical"]])
  end
end

RSpec.describe DSPyRb::Predict, "given a decision another one gave" do
  let(:given) { DSPyRb::Noul.new(confidence: 0.4, value: true, probability: 0.7) }

  it "passes it on as DSPy's own, made as its input's declared class, which DSPy takes without a word" do
    paging = [DSPyRb::Types::Noul[true => "Blocked", false => "Usable"], DSPyRb::Types::Boolean].map do |type|
      signature = Class.new(DSPyRb::Signature) do
        input :urgent, type
        output :page
      end

      described_class[signature]
    end

    logs = paging.map do |predictor|
      fresh_python(lm: DSPyRb::DummyLM[[{ page: "Yes." }]], logging: true) { logged { predictor.call(urgent: given) } }
    end

    expect(logs).to match([exclude("Type mismatch"), include("Type mismatch for field 'urgent'")])
  end
end

RSpec.describe DSPyRb::Predict, "with an LM and options of its own", :one_python do
  let(:own) { DSPyRb::DummyLM[[{ answer: "Own." }]] }

  it "calls its own LM ahead of the one in force, keeps it in its copies, and with_lm(nil) drops it" do
    script({ fields: { answer: "In force." } })

    predictor = described_class["question -> answer", lm: own].with_instructions("Answer.")

    expect([predictor.lm, predictor.call(question: "?").answer, recorded]).to eq([own, "Own.", []])
    expect(predictor.with_lm(nil).lm).to be_nil
    expect([DSPyRb::ChainOfThought["q -> a", lm: own], DSPyRb::ReAct["q -> a", tools: [], lm: own]].map(&:lm))
      .to all(equal(own))
  end

  it "goes to a call's own LM and options ahead of its own, merged over them, under the gates and listeners" do
    script({ fields: { answer: "Paris" } })

    seen = []
    predictor = described_class["question -> answer", lm: own, config: { temperature: 0.2, max_tokens: 50 }]
    hooks = { before_call: ->(call) { seen << call.model }, on_call: ->(call) { seen << call.settings.to_h } }
    result = DSPyRb.context(**hooks) { predictor.call(question: "?", lm: openai, config: { temperature: 0.9 }) }

    expect(seen).to eq(["openai/gpt-4.1-mini", { temperature: 0.9, max_tokens: 50 }])
    expect(result.spend.calls.map(&:model)).to eq(["openai/gpt-4.1-mini"])
  end
end

RSpec.describe DSPyRb::Predict, "holding a DummyLM's list of answers, with another in force", :one_python do
  it "answers from its own list, the one in force's left as it was" do
    own = DSPyRb::DummyLM[[{ answer: "Own." }]]
    in_force = DSPyRb::DummyLM[[{ answer: "In force." }]]
    answer = DSPyRb.context(lm: in_force) { described_class["question -> answer", lm: own].call(question: "?").answer }

    expect([answer, own.next_index, in_force.next_index]).to eq(["Own.", nil, 0])
  end
end

RSpec.describe DSPyRb::Predict, "given options of an LM's it cannot take", :one_python do
  it "refuses a key or host in its options, at the call too, lm: of no LM, and options on a ReAct, as DSPy's" do
    script({ fields: { answer: "Paris" } })

    host = "api_base: is refused in config, which keeps its LM's model, host and key"

    expect { described_class["q -> a", config: { api_base: "x" }] }.to raise_error(DSPyRb::Error, /\A#{host}/)
    expect { described_class["q -> a", config: { api_key: "x" }] }.to raise_error(DSPyRb::Error, /\Aapi_key: is/)

    expect { described_class["q -> a", lm: "openai/m"] }
      .to raise_error(DSPyRb::Error, "DSPyRb::Predict cannot take lm as given")

    expect { DSPyRb::ReAct["q -> a", tools: [], config: {}] }.to raise_error(ArgumentError, /config/)

    expect { described_class["question -> answer"].call(question: "?", config: { base_url: "http://elsewhere" }) }
      .to raise_error(DSPyRb::Error, /\Abase_url: is refused in config/)

    expect { described_class["question -> answer"].call(question: "?", lm: "openai/m") }
      .to raise_error(DSPyRb::Error, "DSPyRb::Predict#call cannot take lm as given")

    expect(recorded).to eq([])
  end
end

RSpec.describe DSPyRb::Predict, "saving and loading its LM", :one_python do
  let(:lm) { DSPyRb::LM["openai/gpt-4.1-mini", temperature: 0.5, api_key_env: "OPENAI_API_KEY"] }

  it "saves it as DSPy does, and loads one Python saved, its host dropped as DSPy's default drops it" do
    dumped = Support.python_json(<<~PYTHON)
      import json, dspy
      predict = dspy.Predict("question -> answer")
      predict.lm = dspy.LM("openai/gpt-4.1-mini", temperature=0.5, api_base="http://elsewhere")
      print(json.dumps(predict.dump_state()))
    PYTHON

    hosted = DSPyRb::LM["openai/gpt-4.1-mini", temperature: 0.5, api_base: "http://elsewhere"]
    loaded = described_class["question -> answer"].load_state(dumped).lm.description
    options = dumped["lm"].except("_dspy_lm_class", "model", "api_base").transform_keys(&:to_sym)

    expect(described_class["question -> answer", lm: hosted].dump_state).to eq(dumped)
    expect([loaded.model, loaded.options]).to eq(["openai/gpt-4.1-mini", options])
  end

  it "keeps its own through its own load, a file holding none and an optimizer that resets it, never saving its key" do
    predictor = described_class["question -> answer", lm:]
    trainset = [DSPyRb::Example[question: "?", answer: "4"].with_inputs(:question)]
    state = predictor.dump_state
    bare = described_class["question -> answer"].dump_state

    expect([predictor.load_state(state).lm, predictor.load_state(bare).lm, state.to_s.include?("spec-openai-key")])
      .to eq([lm, lm, false])
    expect(DSPyRb::LabeledFewShot[k: 1].compile(predictor, trainset:).lm).to eq(lm)
  end
end

RSpec.describe DSPyRb::Predict, "saving and loading an LM holding a credential", :one_python do
  it "refuses to save it, naming the option but never its value, and saves with_lm(nil), which a load gives it back" do
    held = DSPyRb::LM["openai/gpt-4.1-mini", aws_secret_access_key: "placeholder-secret"]
    predictor = described_class["question -> answer", lm: held]
    refusal = "the predictor's LM holds aws_secret_access_key, which save would write to the file: " \
              "save with_lm(nil), and a load keeps your code's LM"

    Dir.mktmpdir do |folder|
      path = File.join(folder, "predictor.json")

      expect { predictor.save(path) }.to raise_error(DSPyRb::Refused, refusal)
      expect([File.exist?(path), predictor.load_state(predictor.with_lm(nil).dump_state).lm]).to eq([false, held])
    end
  end

  it "refuses to load state holding one, as 0.6.0 saved it, and keeps its own LM where that state's lm is null" do
    lm = DSPyRb::LM["openai/gpt-4.1-mini", temperature: 0.5, api_key_env: "OPENAI_API_KEY"]
    state = described_class["question -> answer", lm:].dump_state
    held = state.merge("lm" => state["lm"].merge("aws_secret_access_key" => "placeholder-secret"))
    predictor = described_class["question -> answer", lm:]
    refusal = "the LM loaded for the predictor holds aws_secret_access_key, which is refused: " \
              "set its \"lm\" to null in the file to keep your code's LM"

    expect { predictor.load_state(held) }.to raise_error(DSPyRb::Refused, refusal)
    expect(predictor.load_state(held.merge("lm" => nil)).lm).to eq(lm)
  end
end

RSpec.describe DSPyRb::Predict, "with an LM whose key's variable is unset", :one_python do
  it "reads the variable only for a call, so its text, save and load need none" do
    unset = DSPyRb::LM["openai/gpt-4.1-mini", api_key_env: "RUBY_ON_DSPY_SPEC_UNSET_KEY"]
    predictor = described_class["question -> answer", lm: unset]
    loaded = predictor.load_state(predictor.dump_state)

    expect([predictor.instruction, loaded.lm])
      .to eq(["Given the fields `question`, produce the fields `answer`.", unset])
    expect { predictor.call(question: "?") }.to raise_error(DSPyRb::Refused, /\ARUBY_ON_DSPY_SPEC_UNSET_KEY, which/)
  end
end

RSpec.describe DSPyRb::Predict, "saving and loading an LM of its own on a host", :one_python do
  it "loads it back as itself, host and key's variable, though DSPy's load drops a saved host" do
    lm = DSPyRb::LM["openai/gpt-4.1-mini", api_base: "https://proxy.example/v1", api_key_env: "OPENAI_API_KEY"]
    predictor = described_class["question -> answer", lm:]

    expect(predictor.load_state(predictor.dump_state).lm).to equal(lm)
  end
end
