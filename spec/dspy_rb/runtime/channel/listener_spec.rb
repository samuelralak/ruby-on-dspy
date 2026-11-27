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

  let(:listener) { described_class.new(replies.first, channel:) }

  it "reads each of Python's lines as its struct" do
    reply = listener.message('{"id":2,"kind":"described","instruction":"Answer.\n"}')

    expect(reply).to eq(DSPyRb::Wire::Described.new(id: 2, instruction: "Answer.\n"))
  end

  it "keeps an output's nested keys as Strings" do
    reply = listener.message('{"id":3,"kind":"completed","outputs":{"scores":{"Paris":0.9}}}')

    expect(reply.outputs).to eq(scores: { "Paris" => 0.9 })
  end

  it "reads a model call as progress, and a callback by Python's own id beside the request it serves" do
    progress = listener.message(JSON.generate(id: 3, kind: "progress", call: Support.model_call({})))
    tool = listener.message('{"id":9,"kind":"tool","request":3,"tool":"lookup","args":{"q":"x"}}')

    expect([progress.id, progress.call.model]).to eq([3, "task"])
    expect([tool.id, tool.request, tool.args]).to eq([9, 3, { q: "x" }])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Listener, "reading a line that is no message" do
  include Support::ChannelPeer

  let(:listener) { described_class.new(replies.first, channel:) }

  {
    "a repeated key" => '{"id":1,"id":1,"kind":"refused","reason":"r"}',
    "an unknown kind" => '{"id":1,"kind":"wave"}',
    "a missing key" => '{"id":1,"kind":"described"}',
    "an unknown key" => '{"id":1,"kind":"refused","reason":"r","note":"n"}',
    "a null where a key is omittable" => '{"id":null,"kind":"refused","reason":"r"}',
    "a line that is not JSON" => "{"
  }.each do |what, line|
    it "reads #{what} as a Fault, raising nothing" do
      expect(listener.message(line)).to be_a(DSPyRb::Values::Fault)
    end
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Listener, "reading a reply that breaks the wire" do
  include Support::ChannelPeer

  let(:listener) { described_class.new(replies.first, channel:) }

  def completed(**changes)
    JSON.generate({ id: 7, kind: "completed", outputs: { a: "a secret" } }.merge(changes))
  end

  {
    "outputs that are not a Hash" => [{ outputs: [1] }, "outputs"],
    "a negative count" => [{ running: -1 }, "running"],
    "a key it does not have" => [{ note: "a secret" }, "note"]
  }.each do |what, (changes, path)|
    it "names where #{what} departs, never a value, and the request it belongs to" do
      fault = listener.message(completed(**changes))

      expect([fault.reason, fault.request, fault.shape])
        .to eq(["the reply to request 7 breaks the wire at #{path}", 7, DSPyRb::Wire::Completed])
    end
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Listener, "reading a line Ruby cannot place" do
  include Support::ChannelPeer

  let(:listener) { described_class.new(replies.first, channel:) }

  def placed(line) = listener.message(line).then { [_1.request, _1.callback] }

  it "takes a reply's or a model call's request from its id, and a callback's from its request beside its own id" do
    expect(placed('{"id":7,"kind":"described"}')).to eq([7, nil])
    expect(placed('{"id":7,"kind":"progress","call":{}}')).to eq([7, nil])
    expect(placed('{"id":99,"kind":"tool","request":7}')).to eq([7, 99])
    expect(placed('{"id":7,"kind":"wave"}')).to eq([nil, nil])
  end
end
