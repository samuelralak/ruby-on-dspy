# frozen_string_literal: true

RSpec.shared_context "with two sums to bootstrap" do
  let(:trainset) do
    [["What is 2+2?", "4"], ["What is 3+3?", "6"]].map do |question, answer|
      DSPyRb::Example[question:, answer:].with_inputs(:question)
    end
  end

  # Each row's query, then its answer: the first right, the second wrong.
  let(:answers) { [{ query: "2+2" }, { plan: "Add.", answer: "4" }, { query: "3+3" }, { plan: "Add.", answer: "7" }] }

  # DSPy passes a trace too while it bootstraps (dspy/teleprompt/bootstrap.py:209).
  let(:exact) { ->(example, prediction, _trace = nil) { example[:answer] == prediction.answer } }

  def asked(compiled)
    compiled.demos.transform_values { |demos| demos.map { [_1[:question], _1[:augmented]] } }
  end
end

RSpec.describe DSPyRb::BootstrapFewShot, "compiling with a teacher, by DSPy", :one_python, :quiet do
  include_context "with two sums to bootstrap"

  it "keeps the teacher's runs its metric passes, trace in hand, each call through the gates and listeners" do
    traces = []
    gated = []
    calls = []
    teacher = Support::Programs::Querying.new
    metric = ->(example, prediction, trace = nil) { exact[example, prediction].tap { traces << trace.map(&:first) } }
    watched = { before_call: ->(pending) { gated << pending.id }, on_call: ->(call) { calls << call } }

    allow(teacher).to receive(:forward).and_call_original

    compiled = DSPyRb.context(lm: DSPyRb::DummyLM[answers], **watched) do
      described_class[metric:, max_labeled_demos: 1].compile(Support::Programs::Querying.new, trainset:, teacher:)
    end

    expect(teacher).to have_received(:forward).twice
    expect(traces).to eq([%w[query answer.predict]] * 2)
    expect(asked(compiled)).to eq("query" => [["What is 2+2?", true]], "answer.predict" => [["What is 2+2?", true]])
    expect([calls.map(&:component), calls.map(&:id)]).to eq([%w[query answer.predict] * 2, gated])
  end
end

RSpec.describe DSPyRb::BootstrapFewShot, "compiling with a teacher's own LM or tools, by DSPy", :one_python, :quiet do
  include_context "with two sums to bootstrap"

  it "runs the teacher on teacher_settings' LM, which the calls made in its callbacks inherit" do
    options = { metric: exact, teacher_settings: { lm: DSPyRb::DummyLM[answers] }, max_labeled_demos: 0 }
    compiled = described_class[**options].compile(Support::Programs::Querying.new, trainset:)

    expect(asked(compiled)).to eq("query" => [["What is 2+2?", true]], "answer.predict" => [["What is 2+2?", true]])
  end

  it "calls a bare ReAct teacher's own tools, not the student's of the same name" do
    ran = []
    search = Class.new(DSPyRb::Tool) { tool_name "search" }
    look = { next_thought: "Look.", tool_calls: { tool_calls: [{ name: "search", args: {} }] } }
    done = { next_thought: "Done.", tool_calls: { tool_calls: [{ name: "submit", args: { answer: "4" } }] } }

    tools = %w[student teacher].map do |whose|
      search.new.tap { _1.define_singleton_method(:call) { ran << [whose, DSPyRb.lm] } }
    end

    student, teacher = tools.map { DSPyRb::ReAct["question -> answer", tools: [_1]] }

    lm = DSPyRb::DummyLM[[look, done]]

    DSPyRb.context(lm:) do
      described_class[max_labeled_demos: 0].compile(student, trainset: trainset.first(1), teacher:)
    end

    expect(ran).to eq([["teacher", lm]])
  end
end

RSpec.describe DSPyRb::BootstrapFewShot, "compiling a Module given a History, by DSPy", :one_python, :quiet do
  it "calls it back with each row's History, keeping the runs its metric passes as DSPy does" do
    thread = DSPyRb::History[messages: [{ message: "Where is my order?", reply: "It ships today." }]]
    trainset = [DSPyRb::Example[message: "Which day?", thread:, reply: "Friday."].with_inputs(:message, :thread)] * 2
    exact = ->(example, prediction, _trace = nil) { example[:reply] == prediction.reply }

    compiled = DSPyRb.context(lm: DSPyRb::DummyLM[[{ reply: "Friday." }] * 2]) do
      described_class[metric: exact].compile(Support::Programs::Replying.new, trainset:)
    end

    expect(compiled.demos["reply"].map { _1[:augmented] }).to eq([true, true])
  end
end

RSpec.describe DSPyRb::BootstrapFewShot, "given what it cannot compile" do
  include_context "with two sums to bootstrap"

  it "refuses a row whose input DSPy reserves for a predictor it calls, or a teacher of no program" do
    reserved = [DSPyRb::Example[question: "?", lm: "x", answer: "4"].with_inputs(:question, :lm)]
    optimizer = described_class[metric: exact]

    expect { optimizer.compile(DSPyRb::Predict["question -> answer"], trainset: reserved) }.to raise_error(
      DSPyRb::Error,
      "DSPyRb::BootstrapFewShot#compile's example 0 takes no input named lm: DSPy reserves that name"
    )

    expect { optimizer.compile(DSPyRb::Predict["q -> a"], trainset:, teacher: "a secret") }
      .to raise_error(DSPyRb::Error, "DSPyRb::BootstrapFewShot#compile cannot take teacher as given")
  end

  it "refuses a row whose History holds a key that names no field, before anything is sent" do
    thread = DSPyRb::History[messages: [{ answer: "It ships today." }]]
    rows = [DSPyRb::Example[message: "Which day?", thread:, reply: "Friday."].with_inputs(:message, :thread)]

    expect { described_class[metric: exact].compile(DSPyRb::Predict[Support::Programs::Conversation], trainset: rows) }
      .to raise_error(DSPyRb::Error, /\ADSPyRb::BootstrapFewShot#compile's example 0's input thread.messages\[0\] has/)
  end

  it "refuses two DummyLMs' lists before anything is sent, a copy beside its original too" do
    lm = DSPyRb::DummyLM[answers]
    optimizer = described_class[teacher_settings: { lm: lm.copy(temperature: 0.5) }]

    expect { DSPyRb.context(lm:) { optimizer.compile(DSPyRb::Predict["q -> a"], trainset:) } }
      .to raise_error(DSPyRb::Error, /\ADSPyRb::BootstrapFewShot#compile can't tell two DummyLMs' lists of answers/)
  end
end
