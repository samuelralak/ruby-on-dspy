# frozen_string_literal: true

RSpec.describe "Records in an evaluate and in demos" do
  it "gives a metric and Evaluate's rows a record where DSPy holds a model, and a Hash where it holds a dict" do
    lm = DSPyRb::DummyLM[{ "contact" => { clean: Support::Records::CLEAN } }]
    metric = ->(example, prediction, _trace = nil) { example.clean == prediction.clean ? 1.0 : 0.0 }
    evaluate = DSPyRb::Evaluate[devset: Support::Records::DEVSET, metric:]
    result = evaluate.call(DSPyRb::Predict[Support::Records::Normalize, lm:])
    contact = Support::Records::Contact

    expect(result.results.map { |example, prediction, score| [example.contact.class, prediction.clean.class, score] })
      .to eq([[contact, contact, 1.0], [Hash, contact, 0.0]])
  end

  it "compiles and loads them as records, and as DSPy's dict a demo its record class can't give again" do
    normalize = DSPyRb::Predict[Support::Records::Normalize]
    compiled = DSPyRb::LabeledFewShot[k: 1].compile(normalize, trainset: Support::Records::DEVSET.first(1))
    state = JSON.parse(JSON.generate(compiled.dump_state))

    expect(normalize.load_state(state).demos).to eq(compiled.demos)
    expect(compiled.demos.first.clean).to be_a(Support::Records::Contact)

    state["demos"][0]["clean"].delete("email")

    expect(normalize.load_state(state).demos.first.clean).to eq(state["demos"][0]["clean"])
  end
end

RSpec.describe "Records and decisions in examples" do
  it "log no Type mismatch through Evaluate or a compile, as DSPy by hand given its own models logs none" do
    triage = Class.new(DSPyRb::Signature) do
      input :contact, Support::Records::Contact
      input :urgent, DSPyRb::Types::Noul[true => "Blocked", false => "Usable"]
      output :clean, Support::Records::Contact
    end

    urgent = DSPyRb::Noul.new(value: true, confidence: 0.9)
    rows = [Support::Records::DEVSET.first.copy(urgent:).with_inputs(:contact, :urgent)]
    random_search = DSPyRb::BootstrapFewShotWithRandomSearch[metric: ->(*) { 1.0 }, num_candidate_programs: 1]

    logs = fresh_python(lm: DSPyRb::DummyLM[{ "Ana" => { clean: Support::Records::CLEAN } }], logging: true) do
      logged do
        DSPyRb::Evaluate[devset: rows, metric: ->(*) { 1.0 }].call(DSPyRb::Predict[triage])
        random_search.compile(DSPyRb::Predict[triage], trainset: rows, valset: rows)
      end
    end

    expect(logs).not_to include("Type mismatch")
  end
end
