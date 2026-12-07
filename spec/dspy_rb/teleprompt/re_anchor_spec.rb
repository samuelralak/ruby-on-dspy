# frozen_string_literal: true

RSpec.shared_context "with three tickets, a model over-calling two as urgent" do
  # Each ticket's label, and how likely the model thinks it urgent.
  let(:tickets) do
    { "The site is down." => [true, 0.9], "Change my email." => [false, 0.6], "Add dark mode." => [false, 0.6] }
  end

  let(:trainset) do
    tickets.map { |ticket, (urgent, _)| DSPyRb::Example[ticket:, urgent:, category: "bug"].with_inputs(:ticket) }
  end

  # The model's evidence for each ticket, keyed by it, category always rightly bug.
  let(:lm) do
    category = { probabilities: { billing: 0.1, bug: 0.9 }, confidence: 0.8 }

    DSPyRb::DummyLM[tickets.to_h { |ticket, (_, noul)| [ticket, { plan: "Read it.", urgent: { noul: }, category: }] }]
  end

  let(:metric) { ->(example, prediction) { example[:urgent] == prediction.urgent && prediction.category == "bug" } }

  let(:urgent) { { "threshold" => 0.5, "instructions" => "Is it urgent?", "criteria" => { "true" => "It is down." } } }

  let(:category) { { "instructions" => "Which team owns it?" } }

  # Urgent's threshold fitted between the tickets' 0.6 and 0.9, the rest of its settings kept.
  let(:fitted) { { urgent: { **urgent, "threshold" => 0.8 }, category: } }

  let(:triage) { DSPyRb::Predict[Support::Programs::Triage].with_fields(urgent:, category:) }

  def calibrated(student, **options)
    DSPyRb.context(lm:) { described_class[metric:, require_cache: false, **options].compile(student, trainset:) }
  end
end

RSpec.describe DSPyRb::ReAnchor, "fitting a predictor's decisions, by DSPy", :one_python, :quiet do
  include_context "with three tickets, a model over-calling two as urgent"

  it "fits urgent's threshold on a copy, its instructions and criteria kept, saved and loaded whole" do
    copy = calibrated(triage)

    expect(copy.fields).to eq(fitted)
    expect(triage.fields[:urgent]).to eq(urgent)

    Dir.mktmpdir do |folder|
      copy.save(File.join(folder, "triage.json"))

      expect(triage.load(File.join(folder, "triage.json")).fields).to eq(copy.fields)
    end
  end

  it "keeps DSPy's report of the last compile, {} before one, and writes it to log_dir" do
    Dir.mktmpdir do |folder|
      optimizer = described_class[metric:, require_cache: false, log_dir: folder]
      before = optimizer.report

      DSPyRb.context(lm:) { optimizer.compile(triage, trainset:, valset: trainset.last(1)) }

      expect([before, optimizer.report.slice(:train_score_before, :train_score, :val_score_before, :val_score)])
        .to eq([{}, { train_score_before: 0.3333, train_score: 1.0, val_score_before: 0.0, val_score: 1.0 }])
      expect(optimizer.report[:fitted].map { _1.values_at("field", "value", "skipped") })
        .to eq([["urgent", 0.8, nil], ["category", nil, "fitted behavior did not beat the original"]])
      expect(JSON.parse(File.read(File.join(folder, "report.json")))).to eq(JSON.parse(JSON.generate(optimizer.report)))
    end
  end
end

RSpec.describe DSPyRb::ReAnchor, "fitting a program's decisions, by DSPy", :one_python, :quiet do
  include_context "with three tickets, a model over-calling two as urgent"

  it "fits a Module's ChainOfThought by its name, beside its reasoning" do
    thinking = DSPyRb::ChainOfThought[Support::Programs::Triage].with_fields(urgent:, category:)

    desk = Class.new(DSPyRb::Module) do
      define_method(:initialize) { super().tap { @triage = thinking } }

      define_method(:forward) { |ticket:| @triage.call(ticket:) }
    end

    expect(calibrated(desk.new).fields).to eq("triage.predict" => fitted)
  end

  it "raises DSPy's own errors for a DummyLM, which caches nothing, and for a ReAct, which decides nothing" do
    agent = DSPyRb::ReAct[Support::Programs::Triage, tools: [Support::Programs::SearchDocs.new]]

    expect { calibrated(triage, require_cache: nil) }
      .to raise_error(DSPyRb::DSPyError, /\AValueError: Predictors \['self'\] do not cache responses/)

    expect { calibrated(agent) }
      .to raise_error(DSPyRb::DSPyError, /\AValueError: The student must contain at least one Predict with a decision/)
  end
end

RSpec.describe DSPyRb::ReAnchor, "fitting on TypeSafe's Jev, by DSPy", :one_python, :quiet do
  include_context "with three tickets, a model over-calling two as urgent"

  let(:lm) { Support.jev }

  it "fits urgent's threshold from Jev's evidence for each ticket, as from any model's" do
    category = { choice: "bug", probabilities: { billing: 0.1, bug: 0.9 }, confidence: 0.8 }

    Support.script(*tickets.map { |ticket, (_, noul)| { match: ticket, fields: { urgent: { noul: }, category: } } })

    expect(calibrated(triage).fields).to eq(fitted)
  end
end

RSpec.describe DSPyRb::ReAnchor, "fitting a declared Noul, by DSPy", :one_python, :quiet do
  include_context "with three tickets, a model over-calling two as urgent"

  let(:metric) { ->(example, prediction) { example[:urgent] == prediction.urgent? && prediction.category == "bug" } }

  it "fits its threshold as a Boolean's, the metric reading its answer by urgent?" do
    declared = Class.new(DSPyRb::Signature) do
      input :ticket
      output :urgent, DSPyRb::Types::Noul[true => "It is down."], desc: "Must a person act today?"
      output :category, DSPyRb::Types::Literal["billing", "bug"]
    end

    expect(calibrated(DSPyRb::Predict[declared].with_fields(category:)).fields[:urgent]).to eq("threshold" => 0.8)
  end
end

RSpec.describe DSPyRb::ReAnchor, "what it fitted, as DSPy 3.5.0 saved it", :one_python do
  include_context "with three tickets, a model over-calling two as urgent"

  # Kept as 3.5.0 wrote it, its text DSPy's (LICENSE-DSPy), so a later DSPy that can't read it fails here.
  let(:saved) { File.join(Support::ROOT, "spec", "fixtures", "saved", "3.5.0", "calibrated_triage.json") }

  # Its weights pick billing where the model leans to bug.
  let(:weighted) { { **fitted, category: { **category, "weights" => { "billing" => 1.0, "bug" => 0.1 } } } }

  it "loads whole and decides by it, where the student over-calls and leans to bug" do
    keys = %i[urgent category]
    loaded = triage.load(saved)
    decided = ->(program) { DSPyRb.context(lm:) { program.call(ticket: "Change my email.") }.to_h.values_at(*keys) }

    expect(loaded.fields).to eq(weighted)
    expect([decided[loaded], decided[triage]]).to eq([[false, "billing"], [true, "bug"]])
  end
end
