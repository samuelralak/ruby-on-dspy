# frozen_string_literal: true

RSpec.describe DSPyRb::DummyLM, "as it is made" do
  it "takes DSPy's four parameters, each as given, and refuses a misspelled one as Ruby does" do
    adapter = DSPyRb::Adapter.json
    lm = described_class[[{ category: "bug" }], follow_examples: true, reasoning: false, adapter:]

    expect(described_class).not_to be < Dry::Struct
    expect(lm.description.to_h).to eq(
      answers: [{ category: "bug" }],
      follow_examples: true,
      reasoning: false,
      adapter: { kind: "json", options: {} }
    )
    expect(described_class[[]].description.to_h).to eq(answers: [])
    expect { described_class[[], follows_examples: true] }.to raise_error(ArgumentError, /follows_examples/)
  end

  it "takes text-keyed answers by their text, a Symbol key as its String" do
    lm = described_class[{ crashes: { category: "bug" }, "invoice" => { category: "billing" } }]

    expect(lm.description.answers).to eq("crashes" => { category: "bug" }, "invoice" => { category: "billing" })
  end

  it "equals only itself, since each holds answers of its own to use" do
    lm = described_class[[{ category: "bug" }]]

    expect(lm).to eq(lm)
    expect(lm).not_to eq(described_class[[{ category: "bug" }]])
  end
end

RSpec.describe DSPyRb::DummyLM, "given answers it cannot take" do
  def refused(message)
    raise_error(DSPyRb::Error, message)
  end

  it "refuses a value JSON cannot carry, naming its place, and answers of another shape" do
    expect { described_class[[{ category: "bug" }, { due: Time.at(0) }]] }
      .to refused("DSPyRb::DummyLM's answers[1]'s due is a Time, which JSON cannot carry")

    expect { described_class[{ crashes: { due: Time.at(0) } }] }
      .to refused("DSPyRb::DummyLM's answers[\"crashes\"]'s due is a Time, which JSON cannot carry")

    expect { described_class["bug"] }.to refused("DSPyRb::DummyLM cannot take answers as given")
    expect { described_class[{ 1 => {} }] }.to refused("DSPyRb::DummyLM cannot take answers as given")
    expect { described_class[["bug"]] }.to refused("DSPyRb::DummyLM's answers[0] takes values as a Hash, not a String")
  end

  it "refuses a text given twice, as a Symbol and as a String, rather than keep one answer" do
    expect { described_class[{ crashes: { category: "bug" }, "crashes" => { category: "other" } }] }
      .to refused("DSPyRb::DummyLM's answers[\"crashes\"] is given twice, as a Symbol and as a String")
  end
end

RSpec.describe DSPyRb::DummyLM, "made or called wrongly" do
  def refused(message)
    raise_error(DSPyRb::Error, message)
  end

  it "is refused from anything but its description, advising its builder" do
    expect { described_class.new([{ category: "bug" }]) }
      .to refused("DSPyRb::DummyLM.new takes the description Python builds it from: make one with DSPyRb::DummyLM[answers]")
  end

  it "refuses a key or a prompt of no text in a direct call, as an LM does, before any Python starts" do
    DSPyRb::Runtime::Registry.shutdown

    expect { described_class[[]].call("Hi", api_key: "sk-test") }
      .to refused(/\Aapi_key: is refused: set the key in DSPyRb.config.env/)

    expect { described_class[[]].call(5) }.to refused("DSPyRb::DummyLM#call takes a prompt of text, not an Integer")
    expect(DSPyRb::Runtime::Registry.instance_variable_get(:@current)).to be_nil
  end
end

RSpec.describe DSPyRb::DummyLM, "giving its answers' indexes" do
  it "gives each index once, in order, then none" do
    lm = described_class[[{ category: "bug" }, { category: "billing" }]]

    expect(3.times.map { lm.next_index }).to eq([0, 1, nil])
  end

  it "gives each of 4000 indexes to exactly one of 8 threads, though they take turns at each line of its file" do
    lm = described_class[Array.new(4000) { { n: _1 } }]
    taking = -> { [].tap { |taken| while (index = lm.next_index) do taken << index end } }
    file = described_class.instance_method(:next_index).source_location.first

    # Every thread yields at each line, so an index read on one line and counted on the next would go twice.
    switching = TracePoint.new(:line) { Thread.pass if _1.path == file }
    taken = switching.enable(target_thread: nil) { 8.times.map { Support::Bounded.new(&taking) }.flat_map(&:value) }

    expect(taken.sort).to eq((0...4000).to_a)
  end

  it "goes on from a fork's point in both the child and the parent" do
    lm = described_class[[{ category: "bug" }, { category: "billing" }, { category: "other" }]]
    reader, writer = IO.pipe

    lm.next_index

    child = fork { writer.puts(JSON.generate(3.times.map { lm.next_index })) }

    writer.close

    expect(Support.exited(child)).to be_success
    expect(JSON.parse(reader.read)).to eq([1, 2, nil])
    expect(3.times.map { lm.next_index }).to eq([1, 2, nil])
  end
end

RSpec.describe DSPyRb::DummyLM, "as a setting" do
  around do |example|
    saved = DSPyRb.config.lm

    example.run
  ensure
    DSPyRb.config.lm = saved
  end

  it "is taken by config.lm and by a context, and a look-alike is refused by its class" do
    lm = described_class[[{ category: "bug" }]]
    alike = Struct.new(:description, :next_index).new(lm.description, 0)

    DSPyRb.config.lm = lm

    expect(DSPyRb.config.lm).to be(lm)
    expect(DSPyRb.context(lm:) { DSPyRb::Execution::Context.current.lm }).to be(lm)
    expect { DSPyRb.config.lm = alike }.to raise_error(DSPyRb::Error, "DSPyRb.config.lm cannot take the value given")
    expect { DSPyRb.context(lm: alike) { nil } }.to raise_error(DSPyRb::Error, "DSPyRb.context cannot take lm as given")
  end
end

RSpec.describe DSPyRb::DummyLM, "on a host that asks it for each answer" do
  let(:host) { Support.next_asking_host }

  let(:predictor) { DSPyRb::Predict["question -> answer"] }

  around { |example| played(host, example, lm: described_class[[{ answer: "a" }, {}]]) }

  it "answers each next callback with the next answer's index, which its call goes by" do
    expect(2.times.map { predictor.call(question: "?").answer }).to eq(%w[0 1])
  end

  it "answers a ReAct's next callback itself and leaves its tool callback to its tool" do
    react = DSPyRb::ReAct["question -> answer", tools: [Support::Programs::Weather.new]]

    expect(react.call(question: "?").answer).to eq("0, Sunny in Paris")
  end

  it "answers a direct call's next callback too" do
    expect(DSPyRb.config.lm.call("Hi")).to eq(["0"])
  end

  it "leaves an LM refusing a next callback, as a request that takes none" do
    expect { DSPyRb.context(lm: Support::Host::TASK) { predictor.call(question: "?") } }
      .to raise_error(DSPyRb::DSPyError)

    refused = host.requests.size.times.map { host.requests.pop }.find { _1[:kind] == "raised" }

    expect(refused[:error][:message]).to match(/\Arequest \d+ takes no callbacks\z/)
  end
end

RSpec.describe DSPyRb::DummyLM, "on a host that asks a tool of a request that takes none" do
  let(:host) { Support.calling_back_host }

  around { |example| played(host, example, lm: described_class[[{ answer: "a" }]]) }

  it "refuses the callback as under an LM: fatally, as one of a request that takes no callbacks" do
    [DSPyRb.config.lm, Support::Host::TASK].each do |lm|
      expect { DSPyRb.context(lm:) { DSPyRb::Predict["question -> answer"].call(question: "?") } }
        .to raise_error(DSPyRb::DSPyError)
    end

    refusals = host.requests.size.times.map { host.requests.pop }.select { _1[:kind] == "raised" }.map { _1[:error] }

    expect(refusals.map { _1.except(:message) }).to eq([{ ruby_class: "DSPyRb::Error", fatal: true }] * 2)
    expect(refusals.map { _1[:message] }).to all(match(/\Arequest \d+ takes no callbacks\z/))
  end
end

RSpec.describe DSPyRb::DummyLM, "in order, by DSPy", :one_python do
  let(:triage) { DSPyRb::Predict["ticket -> category"] }

  it "gives its answers in order, each call in the spend and seen by on_call: model dummy, no tokens and no cost" do
    lm = described_class[[{ category: "bug" }, { category: "billing" }]]
    seen = []
    predictions = DSPyRb.context(lm:, on_call: ->(call) { seen << call }) { 2.times.map { triage.call(ticket: "?") } }
    calls = predictions.flat_map { _1.spend.calls }

    expect([predictions.map(&:category), calls]).to eq([%w[bug billing], seen])
    expect(calls.map { [_1.model, _1.usage.prompt_tokens, _1.usage.completion_tokens, _1.cost] })
      .to eq([["dummy", 0, 0, nil]] * 2)
    expect(calls.map(&:cost_details).uniq).to eq([{ kind: "unknown", reason: "custom engine has no pricing provider" }])
  end

  it "raises DSPy's AdapterParseError once out of answers, DSPy's own answering only an answer field" do
    DSPyRb.context(lm: described_class[[{ category: "bug" }]]) do
      triage.call(ticket: "?")

      expect { triage.call(ticket: "?") }.to raise_error(DSPyRb::AdapterParseError)
    end

    expect(DSPyRb.context(lm: described_class[[]]) { DSPyRb::Predict["question -> answer"].call(question: "?").answer })
      .to eq("No more responses")
  end

  it "spends two answers on a reply that fails to parse, as DSPy's JSON fallback asks again" do
    DSPyRb.context(lm: described_class[[{ wrong: "x" }, { category: "billing" }, { category: "other" }]]) do
      expect { triage.call(ticket: "?") }.to raise_error(DSPyRb::AdapterParseError)
      expect(triage.call(ticket: "?").category).to eq("other")
    end
  end
end

RSpec.describe DSPyRb::DummyLM, "copied, by DSPy", :one_python do
  let(:triage) { DSPyRb::Predict["ticket -> category"] }

  it "goes on with its script under a copy, which DSPy makes with the copy's options" do
    lm = described_class[[{ category: "bug" }, { category: "billing" }]]
    calls = []

    categories = DSPyRb.context(lm:, on_call: ->(call) { calls << call }) do
      copy = DSPyRb.lm.copy(rollout_id: 1, temperature: 1.0)

      [triage.call(ticket: "?"), DSPyRb.context(lm: copy) { triage.call(ticket: "?") }].map(&:category)
    end

    expect([categories, calls.map { _1.settings.temperature }]).to eq([%w[bug billing], [0.0, 1.0]])
  end
end

RSpec.describe DSPyRb::DummyLM, "read by a listener, by DSPy", :one_python do
  # One Python thread, so a read queued behind the call in flight would never be answered.
  before(:context) { DSPyRb.config.threads = 1 }

  it "gives DSPy's kwargs of the copy in force, on the caller's thread and a callback's, as no model call" do
    ruby = Support::Programs::Answering.new
    evaluate = DSPyRb::Evaluate[devset: [DSPyRb::Example[question: "q"].with_inputs(:question)], metric: ->(*) { 1 }]
    asker = Thread.current
    read = []
    listener = ->(_) { read << [Thread.current == asker, DSPyRb.lm.kwargs] }

    DSPyRb.context(lm: described_class[[{ answer: "a" }, { answer: "b" }]], on_call: listener) do
      DSPyRb.context(lm: DSPyRb.lm.copy(rollout_id: 1, temperature: 1.0)) { ruby.call(question: "q") }

      DSPyRb.context(lm: DSPyRb.lm.copy(rollout_id: 2, temperature: 1.0)) do
        Support.quietly { evaluate.call(ruby) }.value
      end
    end

    dspys = Support.python_json(<<~PYTHON)
      import json
      from dspy.utils import DummyLM
      print(json.dumps([DummyLM([]).copy(rollout_id=n, temperature=1.0).kwargs for n in (1, 2)]))
    PYTHON

    expect(read.map { [_1.first, _1.last[:rollout_id]] }).to eq([[true, 1], [false, 2]])
    expect(read.map { _1.last.transform_keys(&:to_s) }).to eq(dspys)
  end
end

RSpec.describe DSPyRb::DummyLM, "by text, by DSPy", :one_python do
  let(:triage) { DSPyRb::Predict["ticket -> category"] }

  it "finds a text key in the prompt, in either order" do
    tickets = ["The export button crashes the app.", "My invoice is wrong."]
    keyed = { "crashes" => { category: "bug" }, "invoice" => { category: "billing" } }

    [keyed, keyed.to_a.reverse.to_h].each do |answers|
      categories = DSPyRb.context(lm: described_class[answers]) { tickets.map { triage.call(ticket: _1).category } }

      expect(categories).to eq(%w[bug billing])
    end
  end

  it "takes the first key the prompt holds in the order given, one in the adapter's own words among them" do
    own = { "category" => { category: "other" }, "crashes" => { category: "bug" } }
    ticket = "The export button crashes the app."

    categories = [own, own.to_a.reverse.to_h].map do |answers|
      DSPyRb.context(lm: described_class[answers]) { triage.call(ticket:).category }
    end

    expect(categories).to eq(%w[other bug])
  end
end

RSpec.describe DSPyRb::DummyLM, "evaluated on 8 threads, by DSPy", :one_python do
  include Support::Programs

  let(:numbers) { 16.times.map { format("number %02d?", _1) } }

  let(:predictor) { DSPyRb::Predict["question -> answer"] }

  let(:evaluate) do
    devset = numbers.map { DSPyRb::Example[question: "Question #{_1}", answer: "Answer #{_1}"].with_inputs(:question) }

    DSPyRb::Evaluate[devset:, metric: ->(example, prediction) { example[:answer] == prediction.answer }, num_threads: 8]
  end

  it "answers each row by its text, over a predictor and over a Ruby Module" do
    ruby = program { define_method(:forward) { |question:| @answer.call(question:) } }
    keyed = described_class[numbers.to_h { [_1, { answer: "Answer #{_1}" }] }]

    expect(DSPyRb.context(lm: keyed) { [predictor, ruby].map { evaluate.call(_1).score } }).to eq([100.0, 100.0])
  end

  it "gives each answer of a list to exactly one row" do
    listed = described_class[numbers.map { { answer: "Answer #{_1}" } }]
    given = DSPyRb.context(lm: listed) { evaluate.call(predictor).results.map { _2.answer } }

    expect(given.sort).to eq(numbers.map { "Answer #{_1}" })
  end
end

RSpec.describe DSPyRb::DummyLM, "across a restart and a fork, by DSPy", :one_python do
  let(:triage) { DSPyRb::Predict["ticket -> category"] }

  it "keeps its place across a restart, and in a fork's child and parent alike" do
    DSPyRb.context(lm: described_class[[{ category: "bug" }, { category: "billing" }, { category: "other" }]]) do
      first = triage.call(ticket: "?").category

      DSPyRb.shutdown
      second = triage.call(ticket: "?").category
      reader, writer = IO.pipe
      child = fork { writer.puts(triage.call(ticket: "?").category) }

      writer.close

      # A child stuck on its parent's Python would wait out a call's whole deadline; it is ended by its pid instead.
      Process.kill("KILL", child) unless reader.wait_readable(30)

      expect(Support.exited(child)).to be_success
      expect([first, second, reader.read.chomp, triage.call(ticket: "?").category]).to eq(%w[bug billing other other])
    end
  end
end

RSpec.describe DSPyRb::DummyLM, "called directly, by DSPy", :one_python do
  # DSPy's own direct call of the DummyLM `answers` make, under `adapter`.
  def said(answers, adapter, **options)
    DSPyRb.context(adapter:) { described_class[answers, **options].call("Capital of France?") }
  end

  it "formats its answer by the adapter in force, as DSPy's lm(prompt) does, and with reasoning gives DSPy's dict" do
    paris = [{ answer: "Paris" }]

    expect(said(paris, DSPyRb::Adapter.chat)).to eq(["[[ ## answer ## ]]\nParis"])
    expect(said(paris, DSPyRb::Adapter.json)).to eq(["{\n  \"answer\": \"Paris\"\n}"])
    expect(said(paris, DSPyRb::Adapter.chat, reasoning: true))
      .to eq([{ "text" => "[[ ## answer ## ]]\nParis", "reasoning_content" => "Some reasoning" }])
  end
end

RSpec.describe DSPyRb::DummyLM, "answering a ChainOfThought, by DSPy", :one_python do
  it "answers from plan, and with written reasoning from reasoning" do
    planned = described_class[[{ plan: "It crashes.", category: "bug" }]]
    reasoned = described_class[[{ reasoning: "It crashes.", category: "bug" }]]
    default = DSPyRb.context(lm: planned) { DSPyRb::ChainOfThought["ticket -> category"].call(ticket: "?") }

    written = DSPyRb.context(lm: reasoned) do
      DSPyRb::ChainOfThought["ticket -> category", reasoning: :written].call(ticket: "?")
    end

    expect([default, written].map { [_1.reasoning, _1.category] }).to eq([["It crashes.", "bug"]] * 2)
  end
end

RSpec.describe DSPyRb::DummyLM, "answering a ReAct, by DSPy", :one_python do
  # A ReAct's two turns: a call of its lookup tool with France, then submit with Paris.
  let(:turns) do
    [
      { next_thought: "Look it up.", tool_calls: { tool_calls: [{ name: "lookup", args: { key: "France" } }] } },
      { next_thought: "Done.", tool_calls: { tool_calls: [{ name: "submit", args: { answer: "Paris" } }] } }
    ]
  end

  # A ReAct's answer, its lookup tool's call `call`.
  def react(lm, call)
    tool = Class.new(Support::Programs::Lookup) { tool_name "lookup" }

    tool.define_method(:call, &call)

    DSPyRb.context(lm:) { DSPyRb::ReAct["question -> answer", tools: [tool.new]].call(question: "?").answer }
  end

  it "takes its turns from the list, its Ruby tool called back between them" do
    lm = described_class[turns]
    events = []
    noted = ->(original) { original.call.tap { events << _1 } }

    allow(lm).to receive(:next_index).and_wrap_original(&noted)

    weather = ->(key:) { "Sunny in #{key}".tap { events << key } }

    expect([react(lm, weather), events]).to eq(["Paris", [0, "France", 1]])
  end

  it "gives a predictor its tool calls the next answer of the same list" do
    lm = described_class[[turns.first, { found: "Paris, its capital" }, turns.last]]
    found = []
    asking = ->(key:) { DSPyRb::Predict["key -> found"].call(key:).found.tap { found << _1 } }

    expect([react(lm, asking), found, lm.next_index]).to eq(["Paris", ["Paris, its capital"], nil])
  end
end

RSpec.describe DSPyRb::DummyLM, "judging for one of DSPy's metrics, by DSPy", :one_python do
  it "answers the judge of a metric measured with no callback of the caller's" do
    lm = described_class[[{ plan: "Both name it.", recall: 1.0, precision: 0.5 }]]
    example = DSPyRb::Example[question: "Capital of France?", response: "Paris"]

    score = DSPyRb.context(lm:) { DSPyRb::Metric.semantic_f1.call(example, DSPyRb::Prediction[response: "Paris"]) }

    expect(score.score).to be_within(1e-12).of(2.0 / 3)
    expect(score.spend.calls.map(&:model)).to eq(["dummy"])
  end
end

RSpec.describe DSPyRb::DummyLM, "cancelled as it gives an index, by DSPy", :one_python do
  let(:entered) { Thread::Queue.new }

  let(:release) { Thread::Queue.new }

  let(:taken) { Thread::Queue.new }

  # Held once Callback#run has found its request open, so the stop lands while next_index runs.
  let(:held) do
    lambda do |original|
      entered << true
      release.pop(timeout: Support::WAIT)

      original.call.tap { taken << _1 }
    end
  end

  it "has used the index its next callback took, so the next call gets the one after" do
    triage = DSPyRb::Predict["ticket -> category"]
    lm = described_class[[{ category: "bug" }, { category: "billing" }]]

    allow(lm).to receive(:next_index).and_wrap_original(&held)

    DSPyRb.context(lm:) do
      calling = Support.quietly { triage.call(ticket: "?") }

      entered.pop(timeout: Support::WAIT)
      calling.raise(Timeout::Error, "cancelled")

      expect { calling.value }.to raise_error(Timeout::Error)

      release << true

      expect(taken.pop(timeout: Support::WAIT)).to eq(0)

      allow(lm).to receive(:next_index).and_call_original

      expect(triage.call(ticket: "?").category).to eq("billing")
    end
  end
end
