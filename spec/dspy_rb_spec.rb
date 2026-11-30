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

    configured = described_class.lm

    described_class.config.lm = nil

    expect([within, configured, described_class.lm]).to eq([inner, Support::Host::TASK, nil])
  end

  it "is the asker's in a tool DSPy calls back, on the gem's own thread" do
    seen = []
    other = DSPyRb::LM["openai/other"]
    tool = Class.new(Support::Programs::Lookup) { tool_name "lookup" }

    tool.define_method(:call) { |key:| key.tap { seen << [DSPyRb.lm, Thread.current] } }

    described_class.context(lm: other) { DSPyRb::ReAct["question -> answer", tools: [tool.new]].call(question: "?") }

    expect(seen.map { |lm, thread| [lm, thread == Thread.current] }).to eq([[other, false]])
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
