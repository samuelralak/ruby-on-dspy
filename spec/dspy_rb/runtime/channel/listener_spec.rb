# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Listener, "reading Python's lines" do
  include Support::ChannelPeer

  it "holds no context of the caller whose first request started it" do
    contexts = Queue.new
    caller_context = DSPyRb::Execution::Context.current.new(on_call: [->(_) {}])
    serve = ->(_, _) { { value: 1 }.tap { contexts << Fiber[DSPyRb::Execution::Context::KEY] } }

    subject = DSPyRb::Execution::Context.within(caller_context) { channel }

    quietly { subject.ask(DSPyRb::Wire::CallRequest, serve:, **Support::ChannelPeer::CALL) }

    reply(tool(1, requested["id"]))

    expect(contexts.pop(timeout: 3)).to be_nil
  end

  it "loses the channel, naming why, when Ruby cannot start a thread for a callback" do
    subject = channel(window: 30)

    allow(Thread).to receive(:new).and_call_original
    allow(Thread).to receive(:new).with(instance_of(DSPyRb::Runtime::Channel::Callback)).and_raise(ThreadError)
    asking = calling(subject)

    reply(tool(1, requested["id"]))

    expect { asking.join(2) }.to raise_error(DSPyRb::Unavailable, /could not start a thread for a callback/)
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Listener, "reading a line" do
  include Support::ChannelPeer

  it "gives each of Python's lines to its request as its struct" do
    asking = describing(channel)
    id = requested["id"]

    reply("{\"id\":#{id},\"kind\":\"described\",\"instruction\":\"Answer.\\n\"}")

    expect(asking.value).to eq(DSPyRb::Wire::Described.new(id:, instruction: "Answer.\n"))
  end

  it "keeps an output's nested keys as Strings" do
    asking = calling(channel)

    reply(id: requested["id"], kind: "completed", outputs: { scores: { Paris: 0.9 } })

    expect(asking.value.outputs).to eq(scores: { "Paris" => 0.9 })
  end

  it "gives a model call to its request, and a callback by Python's own id beside the request it serves" do
    calls = Queue.new
    callbacks = Queue.new
    serve = ->(_, message) { { value: 1 }.tap { callbacks << message } }

    quietly { channel.ask(DSPyRb::Wire::CallRequest, report: calls.method(:<<), serve:, **Support::ChannelPeer::CALL) }

    id = requested["id"]

    reply(progress(id))
    reply(id: 9, kind: "tool", request: id, tool: "lookup", args: { q: "x" })

    expect(calls.pop(timeout: 3).model).to eq("task")
    expect(callbacks.pop(timeout: 3).then { [_1.id, _1.request, _1.args] }).to eq([9, id, { q: "x" }])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Listener, "reading a line that is no message and names no request" do
  include Support::ChannelPeer

  {
    "a repeated key" => ['{"id":1,"id":1,"kind":"wave"}', "a line that is not JSON with distinct keys"],
    "an unknown kind" => ['{"id":1,"kind":"wave"}', "a line of no kind Python writes"],
    "a null id" => ['{"id":null,"kind":"refused","reason":"r"}', "a refused line breaks the wire at id"],
    "a line that is not JSON" => ["{", "a line that is not JSON with distinct keys"]
  }.each do |what, (line, reason)|
    it "reads #{what} as a Fault, raising nothing itself, and loses the channel naming why" do
      expect(met(line)).to eq([DSPyRb::Unavailable, reason])
    end
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Listener, "reading a line that is no message and names its request" do
  include Support::ChannelPeer

  {
    "a missing key" => ['{"id":1,"kind":"described"}', "instruction"],
    "an unknown key" => ['{"id":1,"kind":"refused","reason":"r","note":"n"}', "note"]
  }.each do |what, (line, path)|
    it "reads #{what} as a Fault, raising nothing itself, and fails that request with it" do
      expect(met(line)).to eq([DSPyRb::Malformed, "the reply to request 1 breaks the wire at #{path}"])
    end
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Listener, "reading a reply that breaks the wire" do
  include Support::ChannelPeer

  {
    "outputs that are not a Hash" => [{ outputs: [1] }, "outputs"],
    "a negative count" => [{ running: -1 }, "running"],
    "a key it does not have" => [{ note: "a secret" }, "note"]
  }.each do |what, (changes, path)|
    it "names where #{what} departs, never a value, and fails only the request it belongs to" do
      subject = channel(window: 30)
      asking = calling(subject)
      id = requested["id"]

      reply({ id:, kind: "completed", outputs: { a: "a secret" } }.merge(changes))

      expect { asking.join(3) }
        .to raise_error(DSPyRb::Malformed, "the reply to request #{id} breaks the wire at #{path}")

      expect(subject.lost?).to be(false)
    end
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Listener, "placing a line that breaks the wire" do
  include Support::ChannelPeer

  it "takes a model call's request from its id, and a callback's from its request, answering it by its own id" do
    subject = channel(window: 30)
    asking = quietly { subject.ask(DSPyRb::Wire::CallRequest, serve: ->(*) { { value: 1 } }, **Support::ChannelPeer::CALL) }
    id = requested["id"]

    reply(id:, kind: "progress", call: {})
    reply(id: 99, kind: "tool", request: id)

    expect(requested_within).to include("id" => 99, "kind" => "raised")

    reply(id:, kind: "failed", error: Support::RUBY_ABORT)

    expect([asking.value.spend.unrecorded, asking.value.error.class]).to eq([1, DSPyRb::Malformed])
  end
end
