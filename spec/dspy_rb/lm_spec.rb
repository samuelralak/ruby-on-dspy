# frozen_string_literal: true

RSpec.describe DSPyRb::LM, "as it is made" do
  it "is a program holding the wire's LM, built in one step with DSPy's open option set whole" do
    lm = described_class["openai/gpt-4.1-mini", temperature: 1.0, model_type: "chat", api_key_env: "TASK_KEY"]

    expect(described_class).not_to be < Dry::Struct
    expect(lm.description).to be_a(DSPyRb::Wire::LM)
    expect(lm.description.to_h).to eq(
      model: "openai/gpt-4.1-mini",
      options: { temperature: 1.0, model_type: "chat" },
      api_key_env: "TASK_KEY"
    )
  end

  it "describes itself by a strict value, which refuses an unknown or a missing key rather than dropping it" do
    expect(DSPyRb::Wire::LM.valid?(model: "openai/m", options: {}, temprature: 1.0)).to be(false)
    expect(DSPyRb::Wire::LM.valid?(options: {})).to be(false)
  end

  it "refuses a model or a host of no name as it is made, naming the call, and one of none as needed" do
    expect { described_class[42] }.to raise_error(DSPyRb::Error, "DSPyRb::LM cannot take model as given")
    expect { described_class.host("") }.to raise_error(DSPyRb::Error, "DSPyRb::LM.host cannot take host as given")
    expect { described_class[nil] }.to raise_error(DSPyRb::Error, "DSPyRb::LM needs model")
  end

  it "names a host's own LM" do
    expect(described_class.host(:task).description).to eq(DSPyRb::Wire::HostLM.new(host: "task"))
  end
end

RSpec.describe DSPyRb::LM, "made by new" do
  it "is refused from anything but its description, advising its builders" do
    expect { described_class.new("openai/gpt-4.1-mini") }.to raise_error(
      DSPyRb::Error,
      "DSPyRb::LM.new takes the description Python builds it from: make one with DSPyRb::LM[model] or " \
      "DSPyRb::LM.host(name)"
    )
  end

  it "names a subclass of no name plainly, in each refusal, never as its class prints" do
    unnamed = Class.new(described_class)

    expect { unnamed.new(1) }.to raise_error(
      DSPyRb::Error,
      "an unnamed LM.new takes the description Python builds it from: make one with its [model] or its .host(name)"
    )

    expect { unnamed[42] }.to raise_error(DSPyRb::Error, "an unnamed LM cannot take model as given")
    expect { unnamed.host("") }.to raise_error(DSPyRb::Error, "an unnamed LM.host cannot take host as given")
    expect { unnamed["openai/m"].call(5) }.to raise_error(DSPyRb::Error, /\Aan unnamed LM#call takes a prompt/)
  end
end

RSpec.describe DSPyRb::LM, "given an option it cannot take" do
  it "refuses one JSON cannot carry, or one of no name, naming the call, never the value" do
    expect { described_class["openai/m", temperature: Object.new] }
      .to raise_error(DSPyRb::Error, "DSPyRb::LM's temperature is an Object, which JSON cannot carry")

    expect { described_class["openai/m", **{ 1 => 2 }] }
      .to raise_error(DSPyRb::Error, "DSPyRb::LM takes a name as a String or a Symbol, not an Integer")
  end
end

RSpec.describe DSPyRb::LM, "given a key" do
  def refused
    raise_error(DSPyRb::Error, /\Aapi_key: is refused: set the key in DSPyRb.config.env/)
  end

  it "refuses it on every path a request is made by, without repeating it, before any Python starts" do
    DSPyRb::Runtime::Registry.shutdown

    expect { described_class["openai/gpt-4.1-mini", api_key: "sk-test"] }.to refused
    expect { described_class["openai/gpt-4.1-mini"].call("Hi", api_key: "sk-test") }.to refused
    expect(DSPyRb::Runtime::Registry.instance_variable_get(:@current)).to be_nil
    expect { DSPyRb::Wire::LM.new(model: "openai/m", options: { "api_key" => "sk-test" }) }.to refused

    expect { DSPyRb::Wire::CallRequest.new(**Support::ChannelPeer::CALL, id: 1, lm: { model: "m", options: { api_key: "k" } }) }
      .to refused
  end

  it "carries the refusal into wire.json, for Python's reader" do
    require_relative "../../rakelib/wire/manifest"

    expect(DSPyRb::Wire::Manifest.to_h.dig("shapes", "LM", "options", "value"))
      .to eq("type" => "values", "constraints" => { "excludes" => "api_key" })
  end
end

RSpec.describe DSPyRb::LM, "called directly" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  def asked(kind)
    completing.requests.size.times.map { completing.requests.pop }.select { _1[:kind] == kind }
  end

  it "asks for DSPy's lm(prompt, **options) of its own description, its options whole, and gives DSPy's list" do
    outputs = described_class.host(:other).call("Hi", n: 2, cache: false, rollout_id: 1)

    expect(outputs).to eq(["ok", { "text" => "ok" }])
    expect(outputs).to be_frozen
    expect(asked("generate").map { _1.except(:id, :adapter) }).to eq(
      [{ kind: "generate", lm: { host: "other" }, prompt: "Hi", options: { n: 2, cache: false, rollout_id: 1 } }]
    )
  end

  it "carries the adapter in force, as DSPy's call runs under it, but no component, though a program gives one" do
    lm = described_class.host(:task)

    direct = program do
      define_method(:forward) { |question:| DSPyRb::Prediction[answer: lm.call(question).first] }
    end

    DSPyRb.context(adapter: DSPyRb::Adapter.json) { direct.call(question: "Hi") }

    expect(asked("generate").map { [_1.keys, _1[:adapter]] })
      .to eq([[%i[id kind lm adapter prompt options], { kind: "json", options: {} }]])
  end
end

RSpec.describe DSPyRb::LM, "called directly within a program" do
  include Support::Programs
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  it "reaches the listeners in force and the spend of the program it is called in, with no component" do
    lm = described_class.host(:task)

    both = program do
      define_method(:forward) do |question:|
        lm.call(question)
        @answer.call(question:)
      end
    end

    prediction = nil
    seen = seen_by_on_call { prediction = both.call(question: "Hi") }

    expect(prediction.spend.calls.map { [_1.component, _1.instruction] })
      .to eq([[nil, nil], ["answer", "Described by the host."]])
    expect(seen.map(&:component)).to eq([nil, "answer"])
  end
end

RSpec.describe DSPyRb::LM, "called directly within a tool" do
  let(:host) { Support.calling_back_host }

  around { |example| fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task), &example) }

  # The calling-back host's tool, which calls the host's LM directly.
  let(:asking) do
    Class.new(Support::Programs::Lookup) do
      tool_name "lookup"

      def call(key:)
        DSPyRb::LM.host(:task).call("Weather in #{key}?").first
      end
    end
  end

  it "is made within the callback it serves, on the callback's own channel" do
    answer = DSPyRb::ReAct["question -> answer", tools: [asking.new]].call(question: "?").answer
    generated = host.requests.size.times.map { host.requests.pop }.select { _1[:kind] == "generate" }

    expect([answer, generated.map { _1.slice(:prompt, :within) }])
      .to eq(["ok", [{ prompt: "Weather in Paris?", within: 102 }]])
  end
end

RSpec.describe DSPyRb::LM, "given a prompt it cannot take" do
  it "refuses one that is no text, or no text in UTF-8, naming the call, before any Python starts" do
    DSPyRb::Runtime::Registry.shutdown
    lm = described_class["openai/gpt-4.1-mini"]

    expect { lm.call(5) }.to raise_error(DSPyRb::Error, "DSPyRb::LM#call takes a prompt of text, not an Integer")

    expect { lm.call("\xff".b) }
      .to raise_error(DSPyRb::Error, "DSPyRb::LM#call's prompt is not text in UTF-8 (ASCII-8BIT)")

    expect { lm.call("Hi", stop: Time.at(0)) }
      .to raise_error(DSPyRb::Error, "DSPyRb::LM#call's stop is a Time, which JSON cannot carry")

    expect { lm.call("Hi", **{ 1 => 2 }) }
      .to raise_error(DSPyRb::Error, "DSPyRb::LM#call takes a name as a String or a Symbol, not an Integer")

    expect(DSPyRb::Runtime::Registry.instance_variable_get(:@current)).to be_nil
  end
end

RSpec.describe DSPyRb::LM, "called directly, by DSPy", :one_python do
  it "gives DSPy's outputs, its one call carrying DSPy's own cost and no predictor's facts" do
    Support.script({ text: "Paris." })

    calls = []
    outputs = DSPyRb.context(on_call: ->(call) { calls << call }) { Support.openai.call("Capital of France?") }
    made = calls.first

    expect([outputs, calls.size]).to eq([["Paris."], 1])
    expect([made.component, made.instruction, made.messages.map(&:role)]).to eq([nil, nil, %w[user assistant]])
    expect(made.cost).to be_a(Float).and(be_positive)
  end

  it "raises DSPy's own error for a call DSPy refuses, as in Python" do
    expect { Support.openai.call("Hi", messages: []) }
      .to raise_error(DSPyRb::DSPyError, /\ATypeError: lm\(messages=\[\.\.\.\]\) was removed in DSPy 3\.5/)
  end
end

RSpec.describe DSPyRb::LM, "called directly under an adapter, by DSPy", :one_python do
  around do |example|
    saved = DSPyRb.config.adapter

    example.run
  ensure
    DSPyRb.config.adapter = saved
  end

  it "sends the same request under an adapter as under none, since DSPy's lm(prompt) formats nothing by it" do
    sent = [DSPyRb::Adapter.json, nil].map do |adapter|
      DSPyRb.config.adapter = adapter
      Support.script({ text: "Paris." })
      Support.openai.call("Capital of France?")
      Support.recorded
    end

    expect(sent.map(&:size)).to eq([1, 1])
    expect(sent.first).to eq(sent.last)
  end
end

RSpec.describe DSPyRb::LM, "priced by DSPy from a price map the app names" do
  let(:map) { File.join(Dir.mktmpdir("dspy-rb-prices-"), "prices.json") }

  after { FileUtils.remove_entry(File.dirname(map)) }

  # The one call a direct call of the made-up model makes, in a Python of its own started with `env`.
  def priced(env)
    lm = described_class["openai/#{Support::PriceMap::MODEL}", **Support.openai.description.options]
    calls = []

    Support.fresh_python(lm:, env: Support::KEYS.merge(Support::HUGGING_FACE, env)) do
      Support.script({ text: "Paris." })

      DSPyRb.context(on_call: ->(call) { calls << call }) { lm.call("Capital of France?") }
    end

    calls.first
  end

  it "prices a model the bundled map lacks from the app's own map, once DSPy is told to fetch it, with no network" do
    Support::PriceMap.write(map)

    made = priced("LITELLM_LOCAL_MODEL_COST_MAP" => "False", "LITELLM_MODEL_COST_MAP_URL" => "file://#{map}")

    expect(made.cost).to be_within(1e-12).of(Support::PriceMap.cost(made.usage))
    expect(made.cost_details).to include(kind: "estimate", currency: "USD", model: Support::PriceMap::MODEL)
    expect(made.cost_details[:metadata]).to include("source" => "remote", "is_env_forced" => false)
  end

  it "gives no cost for that model with the bundled map, and DSPy's reason in its details" do
    made = priced({})

    expect([made.cost, made.cost_details])
      .to eq([nil, { kind: "unknown", reason: "a billed token dimension has no known rate" }])
  end
end
