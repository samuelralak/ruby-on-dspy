# frozen_string_literal: true

require_relative "../support/conformance/conformance"
require_relative "../support/conformance/harness"
require_relative "../support/conformance/ledger"
require_relative "../support/conformance/live"

RSpec.describe Conformance::Live, "without what it needs" do
  before { allow(DSPyRb::Runtime::Registry).to receive(:current).and_raise("a Python was started") }

  it "refuses to start with OpenAI's key empty, as the compile cases need it, before a Python or a request" do
    env = { "OPENAI_API_KEY" => "", "ANTHROPIC_API_KEY" => "spec-key", "GEMINI_API_KEY" => "spec-key" }
    live = described_class.new(env:, out: StringIO.new)

    message = "conformance:live needs OPENAI_API_KEY for the compile cases"

    expect { live.run }.to raise_error(Conformance::Missing, message)
  end

  it "refuses to start, naming each file a case reads that no fetch has downloaded, before a Python or a request" do
    allow(Conformance::Fixtures).to receive(:files).and_return(File.join(Support::CACHES, "never-fetched"))

    env = described_class::PROVIDERS.values.to_h { [_1, "spec-key"] }
    message = "conformance:live needs ragqa_arena_tech_examples.jsonl: run `bundle exec rake conformance:fetch` first"

    expect { described_class.new(env:, out: StringIO.new).run }.to raise_error(Conformance::Missing, message)
  end
end

RSpec.describe Conformance::Live::Cut do
  it "cuts an evaluate's devset to five rows while a live run spends, checking its rows, and touches no other" do
    evaluate = Struct.new(:devset) do
      def self.[](devset:, **)
        new(devset)
      end
    end

    evaluate.singleton_class.prepend(described_class)

    whole = evaluate[devset: (1..9).to_a, metric: nil]

    Fiber[Conformance::Live::SPENDING] = true

    cut = evaluate[devset: (1..9).to_a, metric: nil]
    checked = [whole, cut].map { _1.singleton_class.include?(Conformance::Live::Rows) }

    expect([whole.devset.size, cut.devset, checked]).to eq([9, [1, 2, 3, 4, 5], [false, true]])
  ensure
    Fiber[Conformance::Live::SPENDING] = nil
  end
end

RSpec.shared_context "with a live run on the stand-in" do
  include_context "with every LM on the stand-in"

  let(:out) { StringIO.new }

  # Made up, as every LM the run makes takes the stand-in's address.
  let(:keys) { Conformance::Live::PROVIDERS.values.to_h { [_1, "made-up-#{_1.downcase.tr("_", "-")}"] } }

  let(:lines) { out.string.lines.grep(/\A(ok|FAILED) /).map(&:chomp) }

  # Live's own options beside the keys and the output, such as its ledger.
  let(:options) { {} }

  # The run on the stand-in, each case with its own script or the one `scripts` gives it, the smoke with none.
  def ran(scripts = {})
    scripted(scripts)

    # Each compile case on the parity suite's own script, or the one `scripts` gives it.
    allow(Conformance::Compiles).to receive(:failure).and_wrap_original do |failure, kase|
      Support.script(*scripts.fetch(kase.reference, kase.script))
      failure.call(kase)
    end

    Conformance::Harness.logged { Conformance::Live.new(env: keys, out:, **options).run }
  end

  def scripted(scripts)
    allow(Conformance::Translation).to receive(:run).and_wrap_original do |run, kase|
      Support.script(*scripts.fetch(kase.example, kase.script))
      run.call(kase)
    end

    Support.script
  end

  def each_provider(&)
    Conformance::Live::PROVIDERS.keys.flat_map(&)
  end
end

RSpec.describe Conformance::Live, "on the stand-in", :python do
  include_context "with a live run on the stand-in"

  it "runs the smoke, the compile cases and each case on every provider, rows cut to 5, every call at 4,000 tokens" do
    rows = []
    most = []

    allow(DSPyRb::Evaluate).to receive(:new).and_wrap_original do |made, devset, *rest|
      rows << devset.size
      made.call(devset, *rest)
    end

    # Each call's ceiling as it was sent, those of the LM copies DSPy makes among them.
    allow_any_instance_of(Conformance::Ledger).to receive(:call).and_wrap_original do |counted, call|
      most << call.settings.max_tokens
      counted.call(call)
    end

    smoke = described_class::SHAPES.keys.product(%w[chat json xml]).map do |shape, kind|
      "ok smoke: #{shape}, #{kind} adapter"
    end

    compiles = Conformance::Compiles::CASES.map { "ok #{_1.reference} on openai/gpt-6-luna" }
    cases = each_provider { |model| Conformance::CASES.select(&:live).map { "ok #{_1.example} on #{model}" } }

    expect(ran).to be(true)
    expect(lines).to eq(smoke + compiles + cases)
    expect(rows).to eq([2, 5] * 3)
    expect(most.uniq).to eq([4_000])
  end
end

RSpec.describe Conformance::Live, "its stop" do
  it "keeps the 16 calls a stop lets go, at the dearest price, and the gap's worst $0.155 within the approved $0.43" do
    most = described_class::MOST.fetch(:max_tokens)
    prices = Conformance::Ledger::PRICES.values

    # A call's ceiling: 4,000 tokens in, as approved, and MOST out; longer prompts let fewer calls go.
    dearest = prices.map { |input, output| ((4_000 * input) + (most * output)) / 1_000_000.0 }.max

    expect(Conformance::Ledger::CAP + (16 * dearest) + 0.155).to be <= 0.43
  end
end

RSpec.describe Conformance::Live, "on the stand-in, a compile case failing", :python do
  include_context "with a live run on the stand-in"

  it "reports its failure, DSPy's own here, and runs the next" do
    stub_const("Conformance::CASES", [])

    optuna = "optimizers.bootstrap_few_shot_with_optuna"

    expect(ran(optuna => [])).to be(false)

    compiled = lines.grep(/ optimizers\./)

    expect(compiled.size).to eq(Conformance::Compiles::CASES.size)
    expect(compiled.grep(/\AFAILED /)).to contain_exactly(start_with("FAILED #{optuna} on openai/gpt-6-luna: DSPyRb::"))
  end
end

RSpec.describe Conformance::Live, "on the stand-in, failing", :python do
  include_context "with a live run on the stand-in"

  before { stub_const("Conformance::Compiles::CASES", []) }

  it "fails a case at an error of the gem's, though its class is one its case expects, and at an evaluate's rows" do
    failure = DSPyRb::Wire::Failure.new(ancestry: %w[TypeError Exception], message: "no format", retryable: false)

    allow_any_instance_of(Conformance::Examples::TutorialsRag).to receive(:block12)
      .and_raise(DSPyRb::DSPyError.new(failure, DSPyRb::Spend.new))

    expect(ran("index#3" => [], "cheatsheet#9" => [{ text: "nothing parses" }])).to be(false)
    expect(lines.grep(/\AFAILED /).map { _1.split(": ").first(2).join(": ") }).to eq(
      each_provider do |model|
        [
          "FAILED index#3 on #{model}: DSPyRb::AdapterParseError",
          "FAILED cheatsheet#9 on #{model}: Conformance::RowsFailed",
          "FAILED tutorials/rag#12 on #{model}: DSPyRb::DSPyError",
          "FAILED tutorials/rag#14 on #{model}: DSPyRb::DSPyError"
        ]
      end
    )
  end

  it "fails a case whose error, which DSPy's docs code raises on the stand-in too, never comes" do
    stub_const("Conformance::CASES", Conformance::CASES.select { _1.example == "tutorials/rag#12" })

    allow_any_instance_of(Conformance::Examples::TutorialsRag).to receive(:block12).and_return(nil)

    expect(ran).to be(false)
    expect(lines.grep(/\AFAILED /))
      .to eq(each_provider { "FAILED tutorials/rag#12 on #{_1}: tutorials/rag#12 raised no TypeError" })
  end
end

RSpec.describe Conformance::Live, "on the stand-in, a provider refusing", :python do
  include_context "with a live run on the stand-in"

  before { stub_const("Conformance::Compiles::CASES", []) }

  it "fails the case with its error, a wrong key's and never owed, which billed nothing, and runs every other" do
    refused = each_provider { start_with("FAILED index#3 on #{_1}: DSPyRb::LMAuthError: LMAuthError: [#{_1}] scripted") }

    expect(ran("index#3" => [{ status: 401 }])).to be(false)
    expect([out.string[/stopped:|owed/], lines.size]).to eq([nil, 12 + (3 * Conformance::CASES.count(&:live))])
    expect(lines.grep(/\AFAILED /)).to match(refused)
  end
end

RSpec.describe Conformance::Live, "on the stand-in, a provider out of credit", :python do
  include_context "with a live run on the stand-in"

  before { stub_const("Conformance::Compiles::CASES", []) }

  it "owes it from its refusal on, in one owed: line, sends it nothing more, and runs and passes the others" do
    haiku = "anthropic/claude-haiku-5-5"
    first = Conformance::CASES.find(&:live)
    called = []

    allow_any_instance_of(Conformance::Ledger).to receive(:call).and_wrap_original do |counted, call|
      called << call.model
      counted.call(call)
    end

    expect(ran(first.example => [{ match: "claude-haiku-5-5", status: 402 }, *first.script])).to be(true)
    expect(out.string.lines.grep(/\Aowed: /)).to eq(["owed: #{haiku} (LMBillingError: [#{haiku}] scripted failure)\n"])

    # Its three smoke calls and the one refused; each of its cases owed, the refused one among them.
    owed = out.string.scan(/^owed \S+ on #{haiku}$/)

    expect([called.count(haiku), owed.size]).to eq([4, Conformance::CASES.count(&:live)])
  end
end

RSpec.describe Conformance::Live, "on the stand-in, OpenAI out of credit", :python do
  include_context "with a live run on the stand-in"

  let(:options) { { ledger: Conformance::Ledger.new(owed: { "openai/gpt-6-luna" => "LMBillingError: spec" }) } }

  it "owes the compile cases, which need it, and does not pass, though no line failed" do
    stub_const("Conformance::CASES", [])

    owed = Conformance::Compiles::CASES.map { "owed #{_1.reference} on openai/gpt-6-luna" }

    expect(ran).to be(false)
    expect([lines.grep(/\AFAILED /), out.string.lines(chomp: true) & owed]).to eq([[], owed])
  end
end

RSpec.describe Conformance::Live, "on the stand-in, a provider's key unset", :python do
  include_context "with a live run on the stand-in"

  let(:keys) { { "OPENAI_API_KEY" => "made-up-openai-api-key", "ANTHROPIC_API_KEY" => "made-up-anthropic-api-key" } }

  it "skips its smoke and its cases, saying so, and runs every other" do
    gemini = "gemini/gemini-3.1-flash-lite"

    expect(ran).to be(true)
    expect(out.string).to start_with("skipped: #{gemini} (GEMINI_API_KEY not set)\n")
    expect(lines.grep(/Gemini|#{gemini}/)).to eq([])
  end
end

RSpec.describe Conformance::Live, "on the stand-in, stopped off its thread", :python do
  include_context "with a live run on the stand-in"
  include Support::Programs

  # luna's price for the stand-in's 40 tokens in and 8 out, by the run's table.
  let(:price) { ((40 * 0.10) + (8 * 0.50)) / 1_000_000.0 }

  let(:ledger) { Conformance::Ledger.new(cap: 4.5 * price, at_once: 2) }

  let(:options) { { ledger: } }

  it "ends at the Over a case's evaluate of a Module raises, with no request past those in flight" do
    stub_const("Conformance::Live::ADAPTERS", [])
    stub_const("Conformance::Compiles::CASES", [])
    stub_const("Conformance::CASES", Conformance::CASES.select { _1.example == "diving-deeper/react#0" })

    answering = program do
      def forward(question:)
        @answer.call(question:)
      end
    end

    devset = Array.new(5) { DSPyRb::Example[question: "q#{_1}", answer: "Paris"].with_inputs(:question) }
    evaluate = DSPyRb::Evaluate[devset:, metric: ->(_example, _prediction) { true }, num_threads: 2]

    allow_any_instance_of(Conformance::Examples::DivingDeeperReAct).to receive(:block0) { evaluate.call(answering) }

    expect(ran("diving-deeper/react#0" => [{ fields: { answer: "Paris" } }])).to be(false)

    # Each case's script starts the provider's record again, so the ledger's spend counts every provider's calls.
    expect([out.string, recorded.size, ledger.spent <= 4.5 * price])
      .to match([include("stopped: the calls in flight"), a_value_between(3, 4), true])
  end
end

RSpec.describe Conformance::Live, "on the stand-in, its ledger stopped", :python do
  include_context "with a live run on the stand-in"

  let(:options) { { ledger: Conformance::Ledger.new(stopped: "stopped before") } }

  it "sends no request, as the ledger's gate refuses the first call" do
    expect(ran).to be(false)
    expect([out.string, Support.recorded]).to match([include("stopped: stopped before"), be_empty])
  end
end
