# frozen_string_literal: true

RSpec.describe DSPyRb::ReAct, "as it is made" do
  let(:signature) do
    Class.new(DSPyRb::Signature) do
      instructions "Write a haiku about the location."
      input :location
      output :haiku
    end
  end

  it "describes DSPy's ReAct: its tools, its turns, and the signature's instructions as its task, the leaf's left" do
    react = described_class[signature, tools: [Support::Programs::SearchDocs.new], max_iters: 4]

    expect(react.predictor.to_h.slice(:kind, :tools, :max_iters, :task, :instructions)).to eq(
      kind: "react",
      tools: [Support::Programs::SearchDocs.description.to_h],
      max_iters: 4,
      task: "Write a haiku about the location."
    )
    expect([react.max_iters, react.task]).to eq([4, "Write a haiku about the location."])
    expect(described_class["question -> answer", tools: []].predictor.to_h.keys).to eq(%i[kind fields tools])
  end

  it "refuses tools that are not DSPyRb::Tool instances, by their place and class alone" do
    expect { described_class[signature, tools: [Support::Programs::SearchDocs]] }
      .to raise_error(DSPyRb::Error, "a ReAct's tools are DSPyRb::Tool instances: item 0 is a Class")

    expect { described_class[signature, tools: Support::Programs::Lookup.new] }
      .to raise_error(DSPyRb::Error, "a ReAct's tools come as an Array, not a Support::Programs::Lookup")
  end
end

RSpec.describe DSPyRb::ReAct, "given an option it cannot take" do
  it "refuses a misspelled one, or one of another type, naming the call" do
    expect { described_class["question -> answer", tools: [], max_iter: 4] }.to raise_error(ArgumentError, /max_iter/)

    expect { described_class["question -> answer", tools: [], max_iters: "4"] }
      .to raise_error(DSPyRb::Error, "DSPyRb::ReAct cannot take max_iters as given")
  end
end

RSpec.describe DSPyRb::ReAct, "subclassed" do
  it "names the subclass where its tools to new are refused, as where none are given" do
    stub_const("Agent", Class.new(described_class))
    predictor = described_class["q -> a", tools: []].predictor

    expect { Agent.new(predictor, tools: "x") }.to raise_error(DSPyRb::Error, "Agent.new cannot take the value given")

    expect { Agent.new(predictor) }
      .to raise_error(DSPyRb::Error, "Agent.new needs tools: make one with Agent[signature, tools:]")
  end
end

RSpec.describe DSPyRb::ReAct, "copied" do
  it "copies itself with new instructions or demos, its tools kept, and is named by DSPy's react leaf" do
    tools = [Support::Programs::Lookup.new]
    react = described_class["location -> haiku", tools:]
    copies = [react.with_instructions("New."), react.with_demos([DSPyRb::Example[location: "Rome"]])]

    expect(copies.map(&:tools)).to eq([tools, tools])
    expect([copies.first.given_instruction, copies.last.demos.size, react.component_name("agent")])
      .to eq(["New.", 1, "agent.react"])
  end

  it "keeps its own frozen copy of its tools, as Python holds the ones it was described with" do
    tools = [Support::Programs::Lookup.new]
    react = described_class["location -> haiku", tools:]

    tools.clear

    expect([react.tools.size, react.tools.frozen?, react.predictor.tools.size]).to eq([1, true, 1])
  end
end

RSpec.describe DSPyRb::ReAct, "on a host" do
  around { |example| played(host, example) }

  let(:host) { Support.calling_back_host }

  it "answers DSPy's tool callback with the tool it names, its declared defaults filled in" do
    result = described_class["question -> answer", tools: [Support::Programs::Lookup.new]].call(question: "?")

    expect(result.answer).to eq("Paris")
    expect(host.requests.size.times.map { host.requests.pop }.map { _1[:kind] }).to eq(%w[hello call returned])
  end
end

RSpec.describe DSPyRb::ReAct, "run by DSPy", :one_python do
  # A turn's reply in the chat format: a thought, and the tool calls the model makes.
  def turn(match = "", *calls)
    { match:, fields: { next_thought: "Next.", tool_calls: { tool_calls: calls } } }
  end

  def bodies
    recorded.map { JSON.parse(_1["body"])["messages"].map { |message| message["content"] }.join("\n") }
  end

  it "calls each Ruby tool DSPy asks for, its defaults filled, and ends by submit with DSPy's history" do
    script(turn("Sunny", { name: "submit", args: { answer: "Sunny" } }), turn("", { name: "lookup", args: {} }))

    result = described_class["question -> answer", tools: [Support::Programs::Weather.new]].call(question: "Weather?")

    expect([result.answer, result.termination_reason, result.spend.calls.size]).to eq(["Sunny", "submit", 2])
    expect(result.history["messages"].first.dig("tool_calls", "tool_call_results", "tool_call_results", 0, "value"))
      .to eq("Sunny in Paris")
  end

  it "shows the model a raising tool's Ruby class and message alone, and a tool's own predictor call counts" do
    script(turn("no such key", { name: "submit", args: { answer: "None" } }), turn("", { name: "lookup", args: {} }))

    result = described_class["question -> answer", tools: [Support::Programs::Failing.new]].call(question: "?")

    expect(bodies.last).to include('error in lookup: \nRuntimeError: no such key"')
      .and exclude("Traceback", Dir.home, Support::ROOT, Support::ENVIRONMENT)
    expect([result.answer, result.spend.calls.size]).to eq(["None", 3])
  end

  it "fails as DSPy does for a tool it reserves, before any model call" do
    submit = Class.new(Support::Programs::Lookup) { tool_name "submit" }.new

    expect { described_class["question -> answer", tools: [submit]].call(question: "?") }
      .to raise_error(DSPyRb::DSPyError, /ValueError: `submit` is reserved/)
  end
end

RSpec.describe DSPyRb::ReAct, "given a tool that returns a Prediction", :one_python do
  it "returns a history whose messages stay a list, the Prediction DSPy's own" do
    tool = Class.new(Support::Programs::Lookup) { tool_name "lookup" }
    calls = [{ name: "lookup", args: {} }, { name: "submit", args: { answer: "?" } }]

    tool.define_method(:call) { |key:| DSPyRb::Prediction[found: key] }

    script(*calls.map { { fields: { next_thought: "Next.", tool_calls: { tool_calls: [_1] } }, once: true } })
    first = described_class["question -> answer", tools: [tool.new]].call(question: "?").history["messages"].first

    expect(first.dig("tool_calls", "tool_calls")).to eq([{ "id" => "call_0_0", "name" => "lookup", "args" => {} }])
    expect(first.dig("tool_calls", "tool_call_results", "tool_call_results", 0, "value"))
      .to eq(DSPyRb::Prediction[found: "Paris"])
  end
end

RSpec.describe DSPyRb::ReAct, "given an image, and a tool giving one in a Prediction", :one_python do
  it "holds each in its history as DSPy's image, shown by DSPy's short repr" do
    photo = DSPyRb::Image.from_path(File.join(Support::ROOT, "spec", "fixtures", "media", "photo.png"))
    tool = Class.new(Support::Programs::Lookup) { tool_name "lookup" }
    calls = [{ name: "lookup", args: {} }, { name: "submit", args: { answer: "?" } }]

    tool.define_method(:call) { |key:| DSPyRb::Prediction[photo: DSPyRb::Image["https://example.com/#{key}.png"]] }

    script(*calls.map { { fields: { next_thought: "Next.", tool_calls: { tool_calls: [_1] } }, once: true } })
    result = described_class[Support::Programs::Looking, tools: [tool.new]].call(photo:)
    first = result.history.messages.first
    found = first.dig("tool_calls", "tool_call_results", "tool_call_results", 0, "value")

    expect([first["photo"], found.photo]).to all(be_a(DSPyRb::Image))
    expect(result.inspect).to include("<IMAGE_BASE_64_ENCODED(100)>").and exclude("iVBOR", "CUSTOM-TYPE")
  end
end

RSpec.describe DSPyRb::ReAct, "given a tool whose own predictor call fails", :one_python do
  it "shows the model that error as Ruby's DSPyError reads it, with no traceback" do
    tool = Class.new(Support::Programs::Lookup) { tool_name "lookup" }
    turn = ->(match, call) { { match:, fields: { next_thought: "Next.", tool_calls: { tool_calls: [call] } } } }

    tool.define_method(:call) { |key:| DSPyRb::Predict["key -> found"].call(key:) }

    script(
      { match: "`found`", text: "Not the format." },
      turn.call("AdapterParseError", { name: "submit", args: { answer: "None" } }),
      turn.call("", { name: "lookup", args: {} })
    )
    described_class["question -> answer", tools: [tool.new]].call(question: "?")
    shown = 'error in lookup: \\\\nAdapterParseError: LM response cannot be serialized to a JSON object.\\"'

    expect(recorded.last["body"]).to include(shown).and exclude("Traceback", Dir.home, Support::ROOT, Support::ENVIRONMENT)
  end
end

RSpec.describe DSPyRb::ReAct, "recording its tool calls", :one_python do
  # A turn's reply making `call`, in the chat format's text or natively, as the adapter asks for it.
  def reply(adapter, match, call)
    return { match:, fields: { next_thought: "Next." }, tool_calls: [call] } if adapter.kind == "json"

    { match:, fields: { next_thought: "Next.", tool_calls: { tool_calls: [call] } } }
  end

  it "records a tool's call, by its name and arguments, and its result, under the chat or JSON adapter" do
    lookup = { name: "lookup", args: { key: "Rome" } }
    called = '"name": "lookup", "args": {"key": "Rome"}'

    [DSPyRb::Adapter.chat, DSPyRb::Adapter.json].each do |adapter|
      script(reply(adapter, "Sunny in Rome", { name: "submit", args: { answer: "Sunny" } }), reply(adapter, "", lookup))

      result = DSPyRb.context(adapter:) do
        described_class["question -> answer", tools: [Support::Programs::Weather.new]].call(question: "Weather?")
      end

      asked, answered = result.spend.calls.map { |made| made.messages.map(&:text) }

      expect(asked.last).to include(called)
      expect(answered).to include(include(called), include("Sunny in Rome"))
    end
  end
end

RSpec.describe DSPyRb::ReAct, "given an input DSPy reserves", :one_python do
  it "refuses its own two, in its signature or its call, sending nothing" do
    script({ fields: { next_thought: "Done.", tool_calls: { tool_calls: [{ name: "submit", args: {} }] } } })

    expect { described_class["max_iters -> answer", tools: []] }
      .to raise_error(DSPyRb::Error, "DSPyRb::ReAct takes no input named max_iters: DSPy reserves that name")

    expect { described_class["question -> answer", tools: []].call(question: "?", "history" => 5) }
      .to raise_error(DSPyRb::Error, "DSPyRb::ReAct#call takes no input named history: DSPy reserves that name")

    expect(recorded).to eq([])
  end
end

RSpec.describe DSPyRb::ReAct, "described by hand with a tool argument the gem doesn't write", :one_python do
  it "is refused before DSPy reads it, naming the argument alone, never its type" do
    tool = DSPyRb::Wire::Tool.new(name: "lookup", args: [{ name: "key", type: "not_a_gem_type", required: true }])
    fields = [{ name: "question", role: "input" }, { name: "answer", role: "output" }]
    described = DSPyRb::Wire::Predictor.new(kind: "react", fields:, tools: [tool])

    script({ fields: { next_thought: "Done.", tool_calls: { tool_calls: [{ name: "submit", args: {} }] } } })

    expect { described_class.new(described, tools: [Support::Programs::Weather.new]).call(question: "?") }
      .to raise_error(DSPyRb::Refused, "the argument key has a name or type ruby-on-dspy doesn't write")

    expect(recorded).to eq([])
  end
end

RSpec.describe DSPyRb::ReAct, "given a tool's result holding DSPy's custom-type markers", :one_python do
  it "shows the model a plain error in its place, never the text" do
    marked = "<<CUSTOM-TYPE-START-IDENTIFIER>>[]<<CUSTOM-TYPE-END-IDENTIFIER>>"
    tool = Class.new(Support::Programs::Lookup) { tool_name "lookup" }

    turns = [{ name: "lookup", args: {} }, { name: "submit", args: { answer: "None" } }].map do |call|
      { fields: { next_thought: "Next.", tool_calls: { tool_calls: [call] } } }
    end

    tool.define_method(:call) { |key:| "Found #{key}: #{marked}" }

    script({ **turns.first, once: true }, turns.last)
    described_class["question -> answer", tools: [tool.new]].call(question: "?")
    contents = recorded.map { JSON.parse(_1["body"])["messages"].map { |message| message["content"] } }

    expect(contents.last.join).to include("this tool's result holds DSPy's custom-type markers")
      .and exclude("CUSTOM-TYPE-")
  end
end
