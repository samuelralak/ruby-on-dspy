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

  it "refuses a model of no name as it is made, naming the call, and one of none as needed" do
    expect { described_class[42] }.to raise_error(DSPyRb::Error, "DSPyRb::LM cannot take model as given")
    expect { described_class[nil] }.to raise_error(DSPyRb::Error, "DSPyRb::LM needs model")
  end
end

RSpec.describe DSPyRb::LM, "made by new" do
  it "is refused from anything but its description, advising its builders" do
    expect { described_class.new("openai/gpt-4.1-mini") }.to raise_error(
      DSPyRb::Error,
      "DSPyRb::LM.new takes the description Python builds it from: make one with DSPyRb::LM[model]"
    )
  end

  it "names a subclass of no name as Ruby prints it" do
    unnamed = Class.new(described_class)

    expect { unnamed[42] }.to raise_error(DSPyRb::Error, /\A#<Class:0x\h+> cannot take model as given\z/)
    expect { unnamed.new(1) }.to raise_error(DSPyRb::Error, end_with("make one with #{unnamed}[model]"))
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

  it "refuses api_key_env: in a call's options, which DSPy would send to the provider" do
    expect { described_class["openai/gpt-4.1-mini"].call("Hi", api_key_env: "TASK_KEY") }.to raise_error(
      DSPyRb::Error,
      "api_key_env: is refused here: name the key's variable as the LM is made, in DSPyRb::LM[model, api_key_env:]"
    )
  end

  it "carries the refusal into wire.json, for Python's reader" do
    require_relative "../../../rakelib/wire/manifest"

    expect(DSPyRb::Wire::Manifest.to_h.dig("shapes", "LM", "options", "value"))
      .to eq("type" => "values", "constraints" => { "excludes" => "api_key" })
  end
end

RSpec.describe DSPyRb::LM, "copied" do
  it "describes its base and each copy's options in order, for DSPy's own copy, the base left as it was" do
    base = described_class["openai/gpt-4.1-mini", temperature: 0.0, api_key_env: "TASK_KEY"]
    copy = base.copy(rollout_id: 1, temperature: 1.0).copy(top_p: nil)
    described = { model: "openai/gpt-4.1-mini", options: { temperature: 0.0 }, api_key_env: "TASK_KEY" }

    expect(base.description.to_h).to eq(described)
    expect(copy.description.to_h).to eq(described.merge(copies: [{ rollout_id: 1, temperature: 1.0 }, { top_p: nil }]))
  end

  it "refuses what would change its model, host or key, and a key or its variable" do
    lm = described_class["openai/gpt-4.1-mini"]

    expect { lm.copy(api_base: "http://127.0.0.1:1/v1") }.to raise_error(
      DSPyRb::Error,
      "api_base: is refused in a copy, which keeps its LM's model, host and key: for another model, host or " \
      "provider, make a new DSPyRb::LM"
    )

    %i[model kwargs base_url custom_llm_provider api_version headers].each do |name|
      expect { lm.copy(name => "x") }.to raise_error(DSPyRb::Error, /\A#{name}: is refused in a copy/)
    end

    expect { lm.copy(api_key: "sk-test") }.to raise_error(DSPyRb::Error, /\Aapi_key: is refused/)
    expect { lm.copy(api_key_env: "OTHER_KEY") }.to raise_error(DSPyRb::Error, /\Aapi_key_env: is refused/)
  end
end

RSpec.describe DSPyRb::LM, "copied, by DSPy's cache", :one_python do
  it "answers a repeat of a rollout from the cache, sending nothing, and a new rollout with a new call" do
    base = described_class["openai/gpt-4.1-mini", **Support.openai.description.options.except(:cache)]
    question = "Capital of #{SecureRandom.uuid}?"
    calls = []

    Support.script({ fields: { answer: "Paris" } })

    DSPyRb.context(lm: base, on_call: ->(call) { calls << call }) do
      [1, 1, 2].each do |attempt|
        DSPyRb.context(lm: DSPyRb.lm.copy(rollout_id: attempt, temperature: 1.0)) do
          DSPyRb::Predict["question -> answer"].call(question:)
        end
      end
    end

    expect([calls.map(&:cache_hit), Support.recorded.size]).to eq([[false, true, false], 2])
  end
end

RSpec.describe DSPyRb::LM, "read back, by DSPy", :one_python do
  it "gives DSPy's own kwargs, frozen, for a base, its copies, a copy's copy, a key removed and an attribute set" do
    base = described_class["openai/gpt-4.1-mini", temperature: 0.0]
    copy = base.copy(rollout_id: 1, temperature: 1.0)
    lms = [base, copy, copy.copy(top_p: 0.9), copy.copy(temperature: nil), base.copy(cache: false, num_retries: 1)]

    dspys = Support.python_json(<<~PYTHON)
      import dspy, json
      base = dspy.LM("openai/gpt-4.1-mini", temperature=0.0)
      copy = base.copy(rollout_id=1, temperature=1.0)
      lms = [base, copy, copy.copy(top_p=0.9), copy.copy(temperature=None), base.copy(cache=False, num_retries=1)]
      print(json.dumps([lm.kwargs for lm in lms]))
    PYTHON

    expect(lms.map { _1.kwargs.transform_keys(&:to_s) }).to eq(dspys)
    expect(lms.map(&:kwargs)).to all(be_frozen)
  end

  it "never gives its key, nor a value that may be one" do
    headers = { "Authorization" => "Bearer abc" }
    lm = described_class["openai/gpt-4.1-mini", api_key_env: "OPENAI_API_KEY", user: "sk-live-0123456789", headers:]

    expect(lm.kwargs)
      .to eq(temperature: nil, max_tokens: nil, user: "[hidden]", headers: { "Authorization" => "[hidden]" })
  end
end

RSpec.describe DSPyRb::LM, "caching its prompt, by DSPy", :one_python do
  let(:lm) { described_class["anthropic/claude-haiku-4-5", api_base: Support.provider, cache: false, num_retries: 0] }

  it "takes DSPy's CacheConfig as a Hash, in itself and a copy, read back by its fields, a stray key refused" do
    cached = described_class["anthropic/claude-haiku-4-5", prompt_cache: { mode: "auto", prefix: "stable" }]

    expect([cached, cached.copy(prompt_cache: {})].map { _1.kwargs[:prompt_cache] })
      .to eq([{ "mode" => "auto", "prefix" => "stable" }, { "mode" => "auto" }])

    expect { described_class["anthropic/claude-haiku-4-5", prompt_cache: { mood: "auto" }].kwargs }
      .to raise_error(DSPyRb::DSPyError, /\ATypeError: .*unexpected keyword argument 'mood'/)
  end

  it "gives the cache's reads and writes the provider reports in the call's usage, as DSPy reads them" do
    Support.script({ text: "Paris.", usage: [40, 8, 300, 100] })

    calls = []
    cached = { prompt_cache: { prefix: "history" } }

    DSPyRb.context(on_call: ->(call) { calls << call }) { lm.call("Capital of France?", **cached) }

    expect(calls.first.usage.to_h).to include(cached_tokens: 300, cache_creation_tokens: 100)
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
    other = described_class["openai/other"]
    outputs = other.call("Hi", n: 2, cache: false, rollout_id: 1)

    expect(outputs).to eq(["ok", { "text" => "ok" }])
    expect(outputs).to be_frozen
    expect(asked("generate").map { _1.except(:id, :adapter) }).to eq(
      [{ kind: "generate", lm: other.description.to_h, prompt: "Hi", options: { n: 2, cache: false, rollout_id: 1 } }]
    )
  end

  it "carries the adapter in force, as DSPy's call runs under it, but no component, though a program gives one" do
    lm = Support::Host::TASK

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
    lm = Support::Host::TASK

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

  around { |example| played(host, example) }

  # The calling-back host's tool, which calls an LM directly.
  let(:asking) do
    Class.new(Support::Programs::Lookup) do
      tool_name "lookup"

      def call(key:)
        Support::Host::TASK.call("Weather in #{key}?").first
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

  it "raises DSPy's own error for a call DSPy refuses, as in Python, sending and spending nothing" do
    Support.script

    expect { Support.openai.call("Hi", messages: []) }
      .to raise_error(DSPyRb::DSPyError, /\ATypeError: lm\(messages=\[\.\.\.\]\) was removed in DSPy 3\.5/) do |error|
        expect(error.spend).to eq(DSPyRb::Spend.new)
      end

    expect(Support.recorded).to be_empty
  end
end

RSpec.describe DSPyRb::LM, "on a model DSPy's model list says refuses a setting", :one_python do
  it "leaves the setting out, its gate seeing that change and its call lm15's own too" do
    lm = described_class["anthropic/claude-opus-5-5", api_base: Support.provider, temperature: 0.5, num_retries: 0]
    seen = []
    named = ->(call) { seen << call.adaptations.map { [_1.field, _1.action, _1.asked, _1.applied] } }
    dropped = ["config.temperature", "dropped", 0.5, nil]

    Support.script({ text: "Paris." })

    DSPyRb.context(before_call: named, on_call: named) { lm.call("Capital of France?", cache: false) }

    expect(JSON.parse(Support.recorded.first["body"])).not_to have_key("temperature")
    expect(seen).to eq([[dropped], [dropped, ["config.max_tokens", "defaulted", nil, 128_000]]])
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
  let(:map) { File.join(Dir.mktmpdir("ruby-on-dspy-prices-"), "prices.json") }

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

RSpec.describe DSPyRb::LM, "on TypeSafe's Jev, by DSPy", :one_python do
  let(:triage) do
    DSPyRb::Predict[Support::Programs::Triage]
      .with_fields(urgent: { threshold: 0.7 }, category: { instructions: "Which team owns it?" })
      .with_criteria(:urgent, { "true" => "It is down." })
      .with_demos([DSPyRb::Example[ticket: "Refund me.", urgent: false, category: "billing"]])
  end

  it "sends DSPy's state and questions with the key, decides by the settings, and records the state it sent, priced" do
    category = { choice: "bug", probabilities: { billing: 0.2, bug: 0.8 }, confidence: 0.9 }

    Support.script({ fields: { urgent: { noul: 0.65 }, category: }, usage: [150, 0] })

    result = DSPyRb.context(lm: Support.jev) { triage.call(ticket: "The site is down.") }
    sent, = Support.recorded
    body = JSON.parse(sent["body"])
    call = result.spend.calls.first

    expect([sent["path"], sent["headers"]["authorization"], body.dig("state", "demos", 0, "ticket")])
      .to eq(["/v1/systemone", "Bearer spec-typesafe-key", "Refund me."])
    expect(body["questions"].transform_values { _1.slice("instructions", "criteria") }).to eq(
      "urgent" => { "instructions" => "Must a person act today?", "criteria" => { "true" => "It is down." } },
      "category" => { "instructions" => "Which team owns it?", "criteria" => { "billing" => nil, "bug" => nil } }
    )
    expect(call.messages.map { [_1.role, _1.role == "user" ? JSON.parse(_1.text) : _1.text] })
      .to eq([["user", body["state"]], ["assistant", '{"urgent": true, "category": "bug"}']])
    expect([result.to_h, call.usage.prompt_tokens, call.cost]).to eq([{ urgent: false, category: "bug" }, 150, 6.3e-06])
  end
end

RSpec.describe DSPyRb::LM, "on TypeSafe's Jev, given what only a generative model answers", :one_python do
  it "raises DSPy's refusal of a text output, a ChainOfThought or n: before sending, and leaves out temperature" do
    triage = DSPyRb::Predict[Support::Programs::Triage].with_fields(category: { instructions: "Which team owns it?" })
    category = { choice: "bug", probabilities: { billing: 0.2, bug: 0.8 }, confidence: 0.9 }
    asked = [
      [DSPyRb::Predict["ticket -> summary"], Support.jev],
      [DSPyRb::ChainOfThought[Support::Programs::Triage], Support.jev],
      [triage, Support.jev.copy(n: 2)]
    ]

    Support.script({ fields: { urgent: { noul: 0.9 }, category: } })

    refused = asked.map do |program, lm|
      DSPyRb.context(lm:) { program.call(ticket: "x") }
    rescue DSPyRb::DSPyError => e
      e.message[/'\w+'/]
    end

    DSPyRb.context(lm: Support.jev.copy(temperature: 0.5)) { triage.call(ticket: "x") }

    expect([refused, Support.recorded.size]).to eq([["'summary'", "'reasoning'", "'temperature'"], 1])
    expect(Support.recorded.first["body"]).not_to include("temperature")
  end
end

RSpec.describe DSPyRb::LM, "on TypeSafe's Jev, given declared types", :one_python do
  it "asks each by its kind with its declared criteria, and gives DSPy's decisions" do
    severity = { probabilities: { "0": 0.1, "1": 0.2, "2": 0.7 }, confidence: 0.8 }
    category = { choice: "technical", probabilities: { billing: 0.2, technical: 0.8 }, confidence: 0.9 }

    Support.script({ fields: { urgent: { noul: 0.65 }, severity:, category: } })

    result = DSPyRb.context(lm: Support.jev) { DSPyRb::Predict[Support::Programs::Decided].call(ticket: "Down.") }
    asked = JSON.parse(Support.recorded.first["body"])["questions"].transform_values { _1.slice("type", "criteria") }

    expect(asked).to eq(
      "urgent" => { "type" => "noul", "criteria" => { "true" => "Blocked", "false" => "Usable" } },
      "severity" => { "type" => "score", "criteria" => %w[Minor Major Critical] },
      "category" => { "type" => "choice", "criteria" => { "billing" => "Payment", "technical" => "Product bug" } }
    )
    expect([result.urgent?, result[:severity].level, result[:category].value]).to eq([true, 2, "technical"])
  end
end
