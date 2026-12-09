# frozen_string_literal: true

RSpec.describe "Records in an evaluate" do
  let(:lm) { DSPyRb::DummyLM[{ "Ana" => { clean: Support::Records::CLEAN }, "Bo" => { clean: Support::Records::CLEAN } }] }

  let(:contact) { Support::Records::Contact }

  it "gives a metric and Evaluate's rows a record where DSPy holds a model, and a Hash where it holds a dict" do
    seen = Queue.new

    metric = lambda do |example, prediction, _trace = nil|
      seen << [example.clean.class, prediction.clean.class]
      example.clean == prediction.clean ? 1.0 : 0.0
    end

    result = DSPyRb.context(lm:) do
      DSPyRb::Evaluate[devset: Support::Records.devset, metric:].call(DSPyRb::Predict[Support::Records::Normalize])
    end

    expect(Array.new(seen.size) { seen.pop }).to contain_exactly([contact, contact], [Hash, contact])
    expect(result.results.map { |example, prediction, score| [example.contact.class, prediction.clean.class, score] })
      .to eq([[contact, contact, 1.0], [Hash, contact, 0.0]])
  end
end

RSpec.describe "Records in demos" do
  it "compiles and loads them as records, and as DSPy's dict a demo its record class can't give again" do
    trainset = Support::Records.devset.first(1)
    compiled = DSPyRb::LabeledFewShot[k: 1].compile(DSPyRb::Predict[Support::Records::Normalize], trainset:)

    Dir.mktmpdir do |dir|
      path = File.join(dir, "normalize.json")

      compiled.save(path)
      expect(DSPyRb::Predict[Support::Records::Normalize].load(path).demos).to eq(compiled.demos)

      saved = JSON.parse(File.read(path))
      edited = saved["demos"][0]["clean"]

      edited.delete("email")
      File.write(path, JSON.generate(saved))

      expect(DSPyRb::Predict[Support::Records::Normalize].load(path).demos.first.clean).to eq(edited)
    end

    expect(compiled.demos.first.clean).to be_a(Support::Records::Contact)
  end
end

RSpec.describe "Records and decisions in examples" do
  it "log no Type mismatch through Evaluate or a compile, as DSPy by hand given its own models logs none" do
    triage = Class.new(DSPyRb::Signature) do
      input :contact, Support::Records::Contact
      input :urgent, DSPyRb::Types::Noul[true => "Blocked", false => "Usable"]
      output :clean, Support::Records::Contact
    end

    contact = Support::Records::Contact.new(Support::Records::CLEAN)
    row = DSPyRb::Example[contact:, urgent: DSPyRb::Noul.new(value: true, confidence: 0.9), clean: contact]
    rows = [row.with_inputs(:contact, :urgent)]
    metric = ->(_example, _prediction, _trace = nil) { 1.0 }
    random_search = DSPyRb::BootstrapFewShotWithRandomSearch[metric:, num_candidate_programs: 1]

    logs = fresh_python(lm: DSPyRb::DummyLM[{ "Ana" => { clean: Support::Records::CLEAN } }], logging: true) do
      logged do
        DSPyRb::Evaluate[devset: rows, metric:].call(DSPyRb::Predict[triage])
        random_search.compile(DSPyRb::Predict[triage], trainset: rows, valset: rows)
      end
    end

    expect(logs).not_to include("Type mismatch")
  end
end

RSpec.describe "Records in a tool's arguments", :one_python do
  it "gives a tool its record argument unfrozen" do
    quote = { name: "quote_fare", args: { date: { day: 1 } } }
    submit = { name: "submit", args: { answer: "ok" } }

    script(
      { match: "USD", fields: { next_thought: "go", tool_calls: { tool_calls: [submit] } } },
      { match: "", fields: { next_thought: "go", tool_calls: { tool_calls: [quote] } } },
      { match: "", fields: { reasoning: "r", answer: "ok" } }
    )
    DSPyRb::ReAct["question -> answer", tools: [Support::Records::QuoteFare.new]].call(question: "Fare?")

    expect(Support::Records::SEEN.pop).to have_attributes(class: Support::Records::FlightDate, frozen?: false)
  end
end
