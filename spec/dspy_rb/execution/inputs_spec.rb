# frozen_string_literal: true

RSpec.shared_context "with a conversation's thread" do
  let(:predict) { DSPyRb::Predict[Support::Programs::Conversation].predictor }

  def refused(thread, predictor = predict)
    described_class.refuse({ message: "?", thread: }, "Ask#call", predictor)
  end

  def turns(*messages)
    DSPyRb::History[messages:]
  end
end

RSpec.describe DSPyRb::Execution::Inputs, "refusing an input DSPy reserves" do
  it "holds the names DSPy takes from a call, and a ReAct's two more" do
    expect([described_class::RESERVED, described_class::REACT_RESERVED - described_class::RESERVED])
      .to eq([%w[config demos lm signature new_signature], %w[max_iters history]])
  end

  it "refuses each name for its kind, by a Symbol or a String, and takes ReAct's two or another case elsewhere" do
    { "predict" => described_class::RESERVED, "react" => described_class::REACT_RESERVED }.each do |kind, names|
      names.flat_map { [_1, _1.to_sym] }.each do |name|
        expect { described_class.refuse_reserved({ name => 1 }, "Ask#call", kind) }
          .to raise_error(DSPyRb::Error, /\AAsk#call takes no input named #{name}: DSPy reserves that name/)
      end
    end

    expect { described_class.refuse_reserved({ history: 1, "max_iters" => 1, Config: 1 }, "Ask#call", "predict") }
      .not_to raise_error
  end

  it "says where an LM's settings for one call go in place of config: a copy of the LM in force" do
    expect { described_class.refuse_reserved({ config: {} }, "Ask#call") }.to raise_error(
      DSPyRb::Error,
      "Ask#call takes no input named config: DSPy reserves that name for a call's LM settings; for one call, give " \
      "them to a copy of the LM: DSPyRb.context(lm: DSPyRb.lm.copy(temperature: 1.0)) { ... }"
    )
  end
end

RSpec.describe DSPyRb::Execution::Inputs, "refusing a prediction DSPy would move" do
  it "refuses one only of the shape DSPy moves into the call's settings, by Symbol or String keys" do
    [{ type: "content", content: "x" }, { "type" => "content", "content" => "x" }].each do |moved|
      expect { described_class.refuse_reserved({ "prediction" => moved }, "Ask#call") }.to raise_error(
        DSPyRb::Error,
        "Ask#call takes no prediction of type content: DSPy would take it as predicted-outputs settings"
      )
    end

    ["Paris", { "answer" => "Paris" }, { type: "content" }, { type: "text", content: "x" }].each do |kept|
      expect { described_class.refuse_reserved({ prediction: kept }, "Ask#call") }.not_to raise_error
    end
  end
end

RSpec.describe DSPyRb::Execution::Inputs, "given a History key that names no field" do
  include_context "with a conversation's thread"

  it "refuses one, the History's own too, quoting only a name, and takes a key DSPy strips to a field" do
    keyed = "which names no field a message can hold: key each message by message or reply"
    refusals = {
      "thread.messages[1] has the key answer" => turns({ message: "Hi", reply: "Hello" }, { answer: "No." }),
      "thread.messages[0] has the key thread" => turns({ thread: "Hi" }),
      "thread.messages[0] has a key that is not a name" => turns({ "a secret" => "Hi" })
    }

    refusals.each do |refusal, thread|
      expect { refused(thread) }.to raise_error(DSPyRb::Error, "Ask#call's input #{refusal}, #{keyed}")
    end

    expect { refused(turns({ " message " => "Hi", reply: "Hello" })) }.not_to raise_error
  end

  it "takes a ChainOfThought's reasoning, not its plan, and checks no ReAct, which takes a History as data" do
    thought = DSPyRb::ChainOfThought[Support::Programs::Conversation].predictor
    react = DSPyRb::ReAct[Support::Programs::Conversation, tools: []].predictor

    expect { refused(turns({ reasoning: "Late.", reply: "Sorry." }), thought) }.not_to raise_error
    expect { refused(turns({ plan: "Late." }), thought) }.to raise_error(DSPyRb::Error, /plan, .* reply or reasoning\z/)
    expect { refused(turns({ mood: "angry" }), react) }.not_to raise_error
  end
end

RSpec.describe DSPyRb::Execution::Inputs, "given what History[] did not make" do
  include_context "with a conversation's thread"

  it "refuses it, a merged History too, one filled by hand as History[] would, and takes one left out" do
    made = "make one with DSPyRb::History[messages: [...]], with no messages for no earlier turns"
    given = [
      [{ "messages" => [] }, "a Hash"],
      [nil, "nil"],
      [DSPyRb::History.new, "one made otherwise"],
      [turns.merge("role" => "user"), "one made otherwise"],
      [turns.merge("role" => "user").freeze, "one made otherwise"],
      [DSPyRb::History.new.replace("messages" => ["Hi"]), "one made otherwise"]
    ]

    given.each do |thread, what|
      expect { refused(thread) }
        .to raise_error(DSPyRb::Error, "Ask#call's input thread takes a DSPyRb::History, not #{what}: #{made}")
    end

    expect { refused(DSPyRb::History.new.replace("messages" => ["Hi"]).freeze) }
      .to raise_error(DSPyRb::Error, "DSPyRb::History's messages[0] takes values as a Hash, not a String")

    expect { described_class.refuse({ message: "?" }, "Ask#call", predict) }.not_to raise_error
  end
end

RSpec.describe DSPyRb::Execution::Inputs, "given more than one History" do
  include_context "with a conversation's thread"

  it "checks only the first input typed exactly History, as DSPy makes turns of that one alone" do
    signature = Class.new(DSPyRb::Signature) do
      input :earlier, DSPyRb::Types::Optional[DSPyRb::Types::History]
      input :thread, DSPyRb::Types::History
      input :later, DSPyRb::Types::History
      output :reply
    end

    predictor = DSPyRb::Predict[signature].predictor
    data = turns({ mood: "angry" })

    expect { described_class.refuse({ earlier: data, thread: turns, later: data }, "Ask#call", predictor) }
      .not_to raise_error

    expect { described_class.refuse({ thread: data }, "Ask#call", predictor) }
      .to raise_error(DSPyRb::Error, /\AAsk#call's input thread.messages\[0\] has the key mood, /)
  end
end

RSpec.describe DSPyRb::Execution::Inputs, "given a History entry holding tool calls" do
  include_context "with a conversation's thread"

  it "takes the first key holding tool calls with their results, as DSPy shows those under any key" do
    called = { tool_calls: [{ id: "c1", name: "search", args: {} }] }
    results = { tool_call_results: [{ call_id: "c1", name: "search", value: "Friday", is_error: false }] }
    answered = { **called, tool_call_results: results }

    expect { refused(turns({ message: "Hi", calls: answered, reply: "Hello" })) }.not_to raise_error
    expect { refused(turns({ calls: answered, again: answered })) }.to raise_error(DSPyRb::Error, /has the key again, /)
    expect { refused(turns({ calls: called })) }.to raise_error(DSPyRb::Error, /has the key calls, /)
  end
end
