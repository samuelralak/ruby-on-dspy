# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Callback, "serving a callback" do
  include Support::ChannelPeer

  it "runs each callback on a thread of its own, and answers each by Python's id" do
    subject = channel
    second_done = Queue.new
    serve = ->(_, message) { { value: message.id == 1 ? second_done.pop(timeout: 3).then { "one" } : "two" } }

    serving(subject, serve)
    id = requested["id"]

    reply(tool(1, id))
    reply(tool(2, id))
    second = requested

    second_done << :done

    expect([second, requested].map { _1.values_at("id", "kind", "value") }).to eq(
      [[2, "returned", "two"], [1, "returned", "one"]]
    )
  end

  it "still answers when its thread is killed mid-call" do
    subject = channel
    threads = Queue.new

    serving(subject, ->(_, _) { threads << Thread.current and sleep })
    reply(tool(1, requested["id"]))
    threads.pop(timeout: 3).kill

    expect(requested["error"].values_at("ruby_class", "message", "fatal"))
      .to eq(["Thread", "the callback's thread was killed", true])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Callback, "refusing a callback" do
  include Support::ChannelPeer

  it "answers a callback for a request it does not know, or one that takes none, as fatal" do
    subject = channel

    serving(subject, nil)
    id = requested["id"]

    reply(tool(1, id))
    reply(tool(2, 99))

    answers = [requested, requested].sort_by { _1["id"] }

    expect(answers.map { _1["error"].slice("ruby_class", "fatal", "message") }).to eq(
      [
        { "ruby_class" => "DSPyRb::Error", "fatal" => true, "message" => "request #{id} takes no callbacks" },
        { "ruby_class" => "DSPyRb::Error", "fatal" => true, "message" => "no request 99 waits for this callback" }
      ]
    )
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Callback, "for a request that has stopped" do
  include Support::ChannelPeer

  let(:ran) { Queue.new }

  let(:serve) { ->(_, _) { { value: "ran" }.tap { ran << :ran } } }

  it "answers a callback for a request that has answered as fatal, never running its code" do
    subject = channel
    asking = quietly { subject.ask(DSPyRb::Wire::CallRequest, serve:, **Support::ChannelPeer::CALL) }
    id = requested["id"]

    reply(id:, kind: "completed", outputs: {}, running: 1)
    asking.value
    reply(tool(1, id))

    expect(requested["error"].slice("fatal", "message"))
      .to eq("fatal" => true, "message" => "no request #{id} waits for this callback")
    expect(ran).to be_empty
  end

  it "answers a callback for a request Ruby cancelled as fatal, never running its code" do
    subject = channel
    asking = quietly { subject.ask(DSPyRb::Wire::CallRequest, serve:, **Support::ChannelPeer::CALL) }
    id = requested["id"]

    asking.kill

    expect(requested).to eq("kind" => "cancel", "of" => id)

    reply(tool(1, id))

    expect(requested["error"].slice("fatal", "message"))
      .to eq("fatal" => true, "message" => "no request #{id} waits for this callback")
    expect(ran).to be_empty
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Callback, "answering a Ruby exception" do
  include Support::ChannelPeer

  {
    ArgumentError.new("no such city") => { "ruby_class" => "ArgumentError", "fatal" => false },
    NotImplementedError.new("no forward") => { "ruby_class" => "NotImplementedError", "fatal" => false },
    SystemStackError.new("too deep") => { "ruby_class" => "SystemStackError", "fatal" => false }
  }.each do |error, expected|
    it "answers #{error.class} as an exception DSPy handles, as Python's own counterpart is" do
      expect(answered(->(_, _) { raise error }).first).to include(expected).and(exclude("of"))
    end
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Callback, "answering a DSPy error, a value or a fatal exception" do
  include Support::ChannelPeer

  it "names the nested request whose own Python exception a DSPy error carries back" do
    failure = DSPyRb::Wire::Failure.new(ancestry: %w[LMRateLimitError], message: "slow", retryable: true)
    error = DSPyRb::LMRateLimitError.new(failure, DSPyRb::Spend.new, 5)

    expect(answered(->(_, _) { raise error }).first).to include("fatal" => false, "of" => 5)
  end

  it "answers a value JSON cannot carry as an exception, naming where" do
    expect(answered(->(_, _) { { value: Time.at(0) } }).first)
      .to include("ruby_class" => "DSPyRb::Error", "message" => "value is a Time, which JSON cannot carry")
  end

  it "answers an interrupt as fatal, and its request's error, after the reply, is that interrupt" do
    error, asking, id = answered(->(_, _) { raise Interrupt })

    reply(id:, kind: "failed", error: { ancestry: %w[RubyAbort BaseException], message: "m", retryable: false })

    expect(error).to include("ruby_class" => "Interrupt", "fatal" => true)
    expect(asking.value.error).to be_an(Interrupt)
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Callback, "given a callback line that breaks the wire" do
  include Support::ChannelPeer

  it "answers it fatally, so Python's thread returns, and its request's error, after its reply, is Malformed" do
    subject = channel
    asking = quietly { subject.ask(DSPyRb::Wire::CallRequest, serve: ->(*) { { value: 1 } }, **Support::ChannelPeer::CALL) }
    id = requested["id"]

    reply(id: 7, kind: "tool", request: id, tool: "lookup")

    expect(requested).to include("id" => 7, "kind" => "raised")

    reply(id:, kind: "failed", error: { ancestry: %w[RubyAbort BaseException], message: "m", retryable: false })

    expect(asking.value.error).to be_a(DSPyRb::Malformed)
      .and(have_attributes(message: "a callback for request #{id} breaks the wire at args"))
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Callback, "beside a reader that never writes" do
  include Support::ChannelPeer

  it "answers on its own thread, so replies keep arriving while the pipe to Python is full" do
    subject = channel(window: 30)
    small = calling(subject)
    id = requested["id"]
    big = quietly { subject.ask(DSPyRb::Wire::CallRequest, **Support::ChannelPeer::CALL, inputs: { q: "x" * 300_000 }) }

    sleep 0.2

    # The big line fills the pipe, and the refusal's write waits behind it; the reader goes on reading.
    reply(tool(1, 99))
    reply(id:, kind: "completed", outputs: {})

    expect(small.join(2)&.value&.kind).to eq("completed")
    big.kill
  end
end

RSpec.shared_context "with Python asking a request's gates" do
  include Support::ChannelPeer

  # Python asking a gated request's gates of a model call.
  def gate(id, request)
    { id:, kind: "gate", request:, outgoing: { id: "c#{id}", model: "m", messages: [], settings: {}, n: 1 } }
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Callback, "asking a request's gates" do
  include_context "with Python asking a request's gates"

  # The request's gates refuse a gate call; any other callback is answered.
  let(:refusing) do
    ->(_, message) { message.is_a?(DSPyRb::Wire::GateCall) ? raise(IOError, "over budget") : { value: "ok" } }
  end

  it "answers a gate's refusal after a cancel of the outermost request, as a listener's raise stops it" do
    subject = channel
    call = Support::ChannelPeer::CALL
    serve = ->(callback, _) { { value: callback.ask(DSPyRb::Wire::CallRequest, serve: refusing, **call).id } }

    quietly { subject.ask(DSPyRb::Wire::CallRequest, serve:, **call) }

    outer = requested["id"]

    reply(tool(1, outer))
    nested = requested["id"]

    reply(gate(2, nested))

    expect([requested, requested].map { _1.values_at("kind", "of", "id") })
      .to eq([["cancel", outer, nil], ["raised", nil, 2]])
  end

  it "answers a gate that lets the call go with nothing, and stops no request" do
    subject = channel

    serving(subject, ->(*) { {} })
    reply(gate(1, requested["id"]))

    expect(requested).to eq("id" => 1, "kind" => "returned")
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Callback, "bounding a gate's answer" do
  include_context "with Python asking a request's gates"

  it "refuses a call whose gates give no answer within the bound, as a refusal does, and lets their code run on" do
    stub_const("DSPyRb::Runtime::Channel::Callback::BOUND", 0.2)

    subject = channel
    ran = Queue.new

    slow = lambda do |*|
      sleep 0.5
      ran << :on
      {}
    end

    serving(subject, slow)

    id = requested["id"]

    reply(gate(1, id))

    expect(requested).to eq("kind" => "cancel", "of" => id)
    expect(requested["error"].slice("ruby_class", "message", "fatal")).to eq(
      "ruby_class" => "DSPyRb::Error",
      "message" => "a gate gave no answer within 0.2 s; the call was not sent",
      "fatal" => false
    )
    expect(ran.pop(timeout: 2)).to eq(:on)
  end
end
