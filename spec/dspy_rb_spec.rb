# frozen_string_literal: true

RSpec.describe DSPyRb, ".context" do
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  let(:predictor) { DSPyRb::Predict["question -> answer"] }

  def asked
    Support.calls_asked(completing).map { [_1[:lm], _1[:adapter]] }
  end

  it "sends a context's LM and adapter inside it and in the threads started there, the configured ones after" do
    described_class.context(lm: DSPyRb::LM["openai/other"], adapter: DSPyRb::Adapter.json) do
      predictor.call(question: "?")
      Thread.new { predictor.call(question: "?") }.join(Support::WAIT)
    end

    predictor.call(question: "?")

    other = [{ model: "openai/other", options: {} }, { kind: "json", options: {} }]
    task = [{ model: "openai/task", options: {} }, { kind: "chat", options: {} }]

    expect(asked).to eq([other, other, task])
  end

  it "reaches every listener in force with each model call, the outer ones too" do
    outer = []
    inner = []

    described_class.context(on_call: ->(call) { outer << call }) do
      predictor.call(question: "?")

      described_class.context(on_call: ->(call) { inner << call }) { predictor.call(question: "?") }
    end

    expect([outer.size, inner.size]).to eq([2, 1])
  end
end

RSpec.describe DSPyRb, ".context with a gate" do
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  let(:predictor) { DSPyRb::Predict["question -> answer"] }

  it "names a request gated only while a gate is in force, its own or an outer context's" do
    described_class.context(before_call: ->(_) {}) do
      predictor.call(question: "?")

      described_class.context(lm: DSPyRb::LM["openai/other"]) { predictor.call(question: "?") }
    end

    predictor.call(question: "?")

    expect(Support.calls_asked(completing).map { _1[:gated] }).to eq([true, true, nil])
  end
end

RSpec.describe DSPyRb, ".capture" do
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  it "runs a job on a pool thread started earlier under its poster's context" do
    predictor = DSPyRb::Predict["question -> answer"]
    jobs = Queue.new
    worker = Thread.new { while (job = jobs.pop(timeout: Support::WAIT)) do job.call end }

    described_class.context(lm: DSPyRb::LM["openai/other"]) do
      jobs << described_class.capture { predictor.call(question: "?") }
      jobs << -> { predictor.call(question: "?") }
    end

    jobs << nil
    worker.join(Support::WAIT)

    expect(Support.calls_asked(completing).map { _1[:lm][:model] }).to eq(%w[openai/other openai/task])
  end
end

RSpec.describe DSPyRb, ".lm" do
  around { |example| played(Support.calling_back_host, example) }

  it "is the LM calls go to, as dspy.settings.lm: the innermost context's, else config.lm, else nil" do
    inner = DSPyRb::DummyLM[[]]

    within = described_class.context(lm: DSPyRb::LM["openai/outer"]) do
      described_class.context(lm: inner) { described_class.lm }
    end

    expect([within, described_class.lm, without_lm { described_class.lm }]).to eq([inner, Support::Host::TASK, nil])
  end

  it "is DSPy's own in a tool DSPy calls back, as DSPy names it, or the tool's own where it sets one" do
    seen = []
    own = DSPyRb::LM["openai/own"]
    tool = Class.new(Support::Programs::Lookup) { tool_name "lookup" }

    tool.define_method(:call) { |key:| key.tap { seen << [DSPyRb.lm, DSPyRb.context(lm: own) { DSPyRb.lm }] } }

    DSPyRb::ReAct["question -> answer", tools: [tool.new]].call(question: "?")

    expect(seen.map { |dspy, set| [dspy.description, set] }).to eq([[Support::Host::TASK.description, own]])
  end
end

RSpec.describe DSPyRb, ".lm in code DSPy calls back", :one_python, :quiet do
  # Answers on a copy of the LM in force, as a retry does, noting each copy's copies.
  let(:rolling) do
    Class.new(Support::Programs::Logged) do
      def forward(question:)
        lm = DSPyRb.lm.copy(rollout_id: 1)

        log << lm.description.copies

        DSPyRb.context(lm:) { @answer.call(question:) }
      end
    end.new
  end

  let(:rows) { %w[First Second].map { DSPyRb::Example[question: "#{_1}?", answer: _1].with_inputs(:question) } }

  let(:exact) { ->(example, prediction, _trace = nil) { example[:answer] == prediction.answer } }

  it "is an evaluate's, whose copy goes on with a DummyLM's list, in a gate and a metric too" do
    seen = []
    lm = DSPyRb::DummyLM[[{ answer: "First" }, { answer: "Second" }]]
    metric = ->(example, prediction) { exact[example, prediction].tap { seen << DSPyRb.lm.description.copies } }
    gate = ->(_) { seen << DSPyRb.lm.kwargs[:rollout_id] }
    result = DSPyRb.context(lm:, before_call: gate) { DSPyRb::Evaluate[devset: rows, metric:, num_threads: 1].call(rolling) }

    expect([result.score, rolling.log, seen]).to eq([100.0, [[{ rollout_id: 1 }]] * 2, [1, nil] * 2])
  end

  it "is a compile's teacher's, as DSPy copies it for a new round" do
    lm = DSPyRb::DummyLM[[{ answer: "No" }, { answer: "First" }]]
    options = { metric: exact, teacher_settings: { lm: }, max_rounds: 2, max_labeled_demos: 0 }

    DSPyRb::BootstrapFewShot[**options].compile(rolling, trainset: rows.first(1))

    expect(rolling.log).to eq([[{ rollout_id: 1 }], [{ temperature: 1.0, rollout_id: 1 }, { rollout_id: 1 }]])
  end
end

RSpec.describe DSPyRb, ".lm read by a listener in code DSPy calls back", :one_python, :quiet do
  # One Python thread, so a read queued behind the call in flight would never be answered.
  before(:context) { DSPyRb.config.threads = 1 }

  it "gives the kwargs of DSPy's LM there, as a compile's new round copies it" do
    read = []
    rows = [DSPyRb::Example[question: "q", answer: "a"].with_inputs(:question)]
    options = { metric: ->(example, prediction, _trace) { example[:answer] == prediction.answer }, max_rounds: 2 }
    compile = -> { DSPyRb::BootstrapFewShot[**options].compile(Support::Programs::Answering.new, trainset: rows) }

    listener = ->(_) { read << DSPyRb.lm.kwargs[:rollout_id] }

    DSPyRb.context(lm: DSPyRb::DummyLM[[{ answer: "no" }, { answer: "a" }]], on_call: listener) do
      Support.quietly(&compile).value
    end

    expect(read).to eq([nil, 1])
  end
end

RSpec.describe DSPyRb, "given a setting it cannot take" do
  around do |example|
    saved = described_class.config.to_h.slice(:lm, :threads, :env, :environment, :logging, :grace, :before_call)

    example.run
  ensure
    Support.configure(**saved)
  end

  it "refuses it as its own error, naming the setting and never quoting the value" do
    refused = ->(setting) { "DSPyRb.config.#{setting} cannot take the value given" }

    expect { described_class.config.threads = 0 }.to raise_error(DSPyRb::Error, refused[:threads])
    expect { described_class.config.lm = "openai/gpt-4.1-mini" }.to raise_error(DSPyRb::Error, refused[:lm])
    expect { described_class.config.env = { "OPENAI_API_KEY" => 1 } }.to raise_error(DSPyRb::Error, refused[:env])
    expect { described_class.config.environment = 42 }.to raise_error(DSPyRb::Error, refused[:environment])
    expect { described_class.config.logging = "yes" }.to raise_error(DSPyRb::Error, refused[:logging])
    expect { described_class.config.before_call = "no budget" }.to raise_error(DSPyRb::Error, refused[:before_call])

    ["30", nil, -1, -0.5].each do |grace|
      expect { described_class.config.grace = grace }.to raise_error(DSPyRb::Error, refused[:grace])
    end
  end
end

RSpec.describe DSPyRb, "given DSPy's cache options it cannot take" do
  it "refuses each by its key, and any change in place" do
    saved = described_class.config.cache
    refusals = {
      nil => "DSPyRb.config.cache cannot take the value given",
      { memory_max_entrie: 1 } => "DSPyRb.config.cache takes no memory_max_entrie",
      { safe_types: [] } => "DSPyRb.config.cache takes no safe_types",
      { "memory_max_entries" => 1 } => "DSPyRb.config.cache takes memory_max_entries as a Symbol",
      { memory_max_entries: 0 } => "DSPyRb.config.cache cannot take memory_max_entries as given",
      { disk_size_limit_bytes: -1 } => "DSPyRb.config.cache cannot take disk_size_limit_bytes as given",
      { enable_disk_cache: nil } => "DSPyRb.config.cache cannot take enable_disk_cache as given",
      { disk_cache_dir: "" } => "DSPyRb.config.cache cannot take disk_cache_dir as given",
      { disk_cache_dir: "caf\xE9".b } => "DSPyRb.config.cache's disk_cache_dir is not text in UTF-8 (ASCII-8BIT)"
    }

    refusals.each do |cache, refusal|
      expect { described_class.config.cache = cache }.to raise_error(DSPyRb::Error, refusal)
    end

    # The default as a config's first read gives it (dry-configurable's config.rb:58), never a copy open to change.
    expect { described_class.settings[:cache].to_value[:memory_max_entries] = 0 }.to raise_error(FrozenError)

    described_class.config.cache = { disk_cache_dir: "~/answers" }

    expect { described_class.config.cache[:disk_cache_dir] << "/elsewhere" }.to raise_error(FrozenError)
  ensure
    described_class.config.cache = saved
  end
end

RSpec.describe DSPyRb, "given a Pathname for its environment or its cache's folder" do
  it "names the folder in full, as for a String" do
    saved = described_class.config.to_h.slice(:environment, :cache)

    described_class.config.environment = Pathname("~/dspy")
    described_class.config.cache = { disk_cache_dir: Pathname("~/answers") }

    expect(described_class.config.environment).to eq(File.expand_path("~/dspy"))
    expect(described_class.config.cache).to eq(disk_cache_dir: File.expand_path("~/answers"))
  ensure
    Support.configure(**saved)
  end
end

RSpec.describe DSPyRb, "given a context it cannot take" do
  it "refuses a context's LM of no kind it takes, naming the context, though it has a description" do
    described = Struct.new(:description).new(DSPyRb::LM["openai/gpt-4.1-mini"].description)
    given = ["openai/gpt-4.1-mini", DSPyRb::Metric.gsm8k_metric, DSPyRb::Tool, described]

    given.each do |lm|
      expect { described_class.context(lm:) { nil } }
        .to raise_error(DSPyRb::Error, "DSPyRb.context cannot take lm as given")
    end
  end

  it "refuses a listener that takes no call as on_call alone, inside contexts with listeners of their own too" do
    refused = "DSPyRb.context cannot take on_call as given"

    expect { described_class.context(on_call: 2) { nil } }.to raise_error(DSPyRb::Error, refused)

    described_class.context(on_call: ->(_) {}) do
      described_class.context(on_call: ->(_) {}) do
        expect { described_class.context(on_call: 2) { nil } }.to raise_error(DSPyRb::Error, refused)
      end
    end
  end

  it "refuses a gate or an around hook that takes no call, inside a context with one of its own too" do
    refused = ->(hook) { "DSPyRb.context cannot take #{hook} as given" }

    expect { described_class.context(before_call: "budget") { nil } }
      .to raise_error(DSPyRb::Error, refused[:before_call])

    described_class.context(around: ->(&run) { run.call }) do
      expect { described_class.context(around: "tenant") { nil } }.to raise_error(DSPyRb::Error, refused[:around])
    end
  end
end

RSpec.describe DSPyRb, "loaded with RUBY_ON_DSPY_ENVIRONMENT set but empty" do
  it "uses the default folder, as when it's unset" do
    script = 'require "dspy_rb"; print DSPyRb.config.environment'
    out, status = Open3.capture2e({ "RUBY_ON_DSPY_ENVIRONMENT" => "" }, RbConfig.ruby, "-Ilib", "-e", script)

    expect([status.success?, out]).to eq([true, File.expand_path("~/.cache/ruby-on-dspy")])
  end
end
