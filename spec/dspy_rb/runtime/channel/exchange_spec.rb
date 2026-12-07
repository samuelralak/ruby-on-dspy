# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Exchange, "cancelled" do
  include Support::ChannelPeer

  it "writes cancel after its request when its caller stops waiting, and holds its slot until the reply" do
    subject = channel(limit: 1)
    asking = calling(subject)
    id = requested["id"]

    asking.kill

    expect(requested).to eq("kind" => "cancel", "of" => id)

    waiting = calling(subject)

    expect(requests.first.wait_readable(0.3)).to be_nil
    reply(id:, kind: "cancelled")
    reply(id: requested["id"], kind: "completed", outputs: {})
    expect(waiting.join(2)&.value&.kind).to eq("completed")
  end

  it "keeps its window though no one waits: a Python that never answers loses the channel" do
    subject = channel(window: 0.3)
    asking = calling(subject)

    requested
    asking.kill

    expect([losses.pop(timeout: 3), subject.lost?]).to eq([:lost, true])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Exchange, "with model calls still running at its reply" do
  include Support::ChannelPeer

  it "gives each late call to on_call, never to the calls its reply froze" do
    subject = channel
    seen = Queue.new
    asking = quietly { subject.ask(DSPyRb::Wire::CallRequest, report: ->(call) { seen << call }, **Support::ChannelPeer::CALL) }
    id = requested["id"]

    reply(progress(id, model: "early"))
    reply(id:, kind: "completed", outputs: {}, running: 1)

    spend = asking.value.spend

    reply(progress(id, model: "late"))

    expect([seen.pop(timeout: 2).model, seen.pop(timeout: 2).model]).to eq(%w[early late])
    expect([spend.calls.map(&:model), spend.running]).to eq([["early"], 1])
  end

  it "follows a late call for as long as Python writes, however many windows pass before it comes" do
    subject = channel(window: 0.3)
    seen = Queue.new
    asking = quietly { subject.ask(DSPyRb::Wire::CallRequest, report: ->(call) { seen << call }, **Support::ChannelPeer::CALL) }
    id = requested["id"]

    reply(id:, kind: "completed", outputs: {}, running: 1)
    asking.join(2)

    8.times { sleep(0.1).then { alive } }

    reply(progress(id, model: "late"))

    expect([seen.pop(timeout: 2)&.model, subject.lost?]).to eq(["late", false])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Exchange, "with a listener that raises at every call" do
  include Support::ChannelPeer

  let(:seen) { Queue.new }

  # A call whose listener takes each call's model, then raises: the thread asking it, and its id.
  def asked
    report = lambda do |call|
      seen << call.model
      raise "over budget"
    end

    [quietly { channel.ask(DSPyRb::Wire::CallRequest, report:, **Support::ChannelPeer::CALL) }, requested["id"]]
  end

  it "still gives it each late call" do
    asking, id = asked

    reply(id:, kind: "completed", outputs: {}, running: 2)
    asking.join(2)

    %w[first second].each { reply(progress(id, model: _1)) }

    expect([seen.pop(timeout: 2), seen.pop(timeout: 2)]).to eq(%w[first second])
  end

  it "still gives it each call after the one whose raise cancelled the request" do
    asking, id = asked

    reply(progress(id, model: "first"))

    expect { asking.join(2) }.to raise_error(RuntimeError, "over budget")
    expect(requested).to eq("kind" => "cancel", "of" => id)

    %w[second third].each { reply(progress(id, model: _1)) }

    reply(id:, kind: "cancelled")

    expect(Array.new(3) { seen.pop(timeout: 2) }).to eq(%w[first second third])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Exchange, "with a late call that never comes" do
  include Support::ChannelPeer

  it "follows it no longer than its bound, though Python writes on, so its request is let go" do
    stub_const("DSPyRb::Runtime::Channel::Settler::FOLLOW", 0.4)

    subject = channel(window: 0.3)
    asking = quietly { subject.ask(DSPyRb::Wire::CallRequest, **Support::ChannelPeer::CALL) }
    id = requested["id"]

    reply(id:, kind: "completed", outputs: {}, running: 1)
    asking.join(2)

    10.times { sleep(0.1).then { alive } }

    expect([subject.exchange(id), subject.lost?]).to eq([nil, false])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Exchange, "with a late call that cannot be recorded" do
  include Support::ChannelPeer

  # Its reply counts one call running, then the line given ends it; whether Ruby still follows it 0.5 s on.
  def followed(line)
    subject = channel(window: 30)
    asking = quietly { subject.ask(DSPyRb::Wire::CallRequest, **Support::ChannelPeer::CALL) }
    id = requested["id"]

    reply(id:, kind: "completed", outputs: {}, running: 1)
    asking.join(2)
    reply(line.merge(id:))
    sleep 0.5

    [subject.exchange(id).nil?, subject.lost?]
  end

  it "ends its follow at once when Python could not record it" do
    expect(followed(kind: "progress")).to eq([true, false])
  end

  it "ends its follow at once when Ruby could not read it" do
    expect(followed(kind: "progress", call: {})).to eq([true, false])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Exchange, "answered other than as asked" do
  def answered(reply)
    request = DSPyRb::Wire::Describe.new(id: 3, predictor: Support::ChannelPeer::PREDICTOR)

    exchange = described_class.new(request, window: 5)

    exchange.deliver(reply)

    exchange.wait { raise "no reply" }

    exchange
  end

  it "raises the error each reply stands for, with its request and what it spent" do
    error = { ancestry: %w[LMAuthError Exception], message: "no", retryable: false }
    failed = answered(DSPyRb::Wire::Failed.new(id: 3, error:, running: 2)).error

    expect([failed.class, failed.spend.running, failed.request]).to eq([DSPyRb::LMAuthError, 2, 3])
    expect(answered(DSPyRb::Wire::Cancelled.new(id: 3)).error).to be_a(DSPyRb::Cancelled)
    expect(answered(DSPyRb::Wire::Refused.new(id: 3, reason: "no")).error).to be_a(DSPyRb::Refused)
    expect(answered(DSPyRb::Wire::Described.new(id: 3, instruction: "d")).error)
      .to be_a(DSPyRb::Malformed).and(have_attributes(message: "an unexpected described reply", request: 3))
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Exchange, "ended with no reply Ruby can read" do
  include Support::ChannelPeer

  def ended(subject)
    asking = quietly { subject.ask(DSPyRb::Wire::CallRequest, **Support::ChannelPeer::CALL) }
    id = requested["id"]

    reply(progress(id))
    reply(id:, kind: "progress", call: {})
    yield id

    [asking.value.error, id]
  end

  it "raises Malformed for a broken reply, with the calls that arrived and those Ruby could not read" do
    error, id = ended(channel) { reply(id: _1, kind: "completed", outputs: 1) }

    expect([error.class, error.spend.calls.size, error.spend.unrecorded, error.request])
      .to eq([DSPyRb::Malformed, 1, 1, id])
  end

  it "raises Unavailable for a lost Python, with the calls that arrived and those Ruby could not read" do
    error, id = ended(channel) { replies.last.close }

    expect([error.class, error.spend.calls.size, error.spend.unrecorded, error.request])
      .to eq([DSPyRb::Unavailable, 1, 1, id])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Exchange, "made within callbacks" do
  def made(id, parent = nil)
    described_class.new(DSPyRb::Wire::Describe.new(id:, predictor: Support::ChannelPeer::PREDICTOR), window: 5, parent:)
  end

  it "has for its root the request its outermost caller waits on, up every parent" do
    outer = made(1)

    expect([made(3, made(2, outer)).root, outer.root]).to all(equal(outer))
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Exchange, "keeping an error" do
  let(:exchange) do
    described_class.new(DSPyRb::Wire::Describe.new(id: 1, predictor: Support::ChannelPeer::PREDICTOR), window: 5)
  end

  it "keeps only the first, saying whether it kept each, and raises that one" do
    first = RuntimeError.new("first")

    expect([exchange.keep(first), exchange.keep(RuntimeError.new("second"))]).to eq([true, false])
    expect(exchange.error).to equal(first)
  end

  it "keeps none once it has answered, so its reply's error stands" do
    error = { ancestry: %w[LMAuthError Exception], message: "no", retryable: false }

    exchange.deliver(DSPyRb::Wire::Failed.new(id: 1, error:))

    exchange.wait { raise "no reply" }

    expect([exchange.keep(RuntimeError.new("late")), exchange.error]).to match([false, be_a(DSPyRb::LMAuthError)])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Exchange, "with requests made within its callbacks" do
  include Support::ChannelPeer

  it "takes each one's calls and counts into its own spend, as each replies" do
    asking, outer, nested = nesting(channel)

    judged(nested, unrecorded: 1, running: 2)

    expect(requested).to include("id" => 1, "kind" => "returned")

    reply(id: outer, kind: "completed", outputs: {}, unrecorded: 3, running: 4)
    spend = asking.value.spend

    expect([spend.calls.map(&:model), spend.unrecorded, spend.running]).to eq([%w[program judge], 4, 6])
  end

  it "keeps the spend its reply froze, though a request made within it replies after" do
    asking, outer, nested = nesting(channel)

    reply(id: outer, kind: "completed", outputs: {})
    exchange = asking.value

    judged(nested, unrecorded: 1)

    expect(requested).to include("id" => 1, "kind" => "returned")
    expect([exchange.spend.calls.map(&:model), exchange.spend.unrecorded]).to eq([["program"], 0])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Exchange, "streamed" do
  include Support::ChannelPeer

  # A call whose values `stream` takes, asked on a thread of its own: the channel, the thread and the call's id.
  def streaming(stream)
    subject = channel
    asking = quietly { subject.ask(DSPyRb::Wire::CallRequest, **Support::ChannelPeer::CALL, &stream) }

    [subject, asking, requested["id"]]
  end

  def streamed(id, chunk)
    { id:, kind: "streamed", value: { predict_name: "self", signature_field_name: "a", chunk:, is_last_chunk: false } }
  end

  it "gives its block each value on its caller's thread, in order, among its model calls" do
    seen = []
    _, asking, id = streaming(->(value) { seen << [value.chunk, Thread.current] })

    [streamed(id, "Pa"), progress(id), streamed(id, "ris"), { id:, kind: "completed", outputs: {} }].each { reply(_1) }

    expect([asking.value.spend.calls.size, seen]).to eq([1, [["Pa", asking], ["ris", asking]]])
  end

  it "gives its block none once its caller stopped waiting, though Python writes on" do
    seen = []
    subject, asking, id = streaming(->(value) { (seen << value.chunk).then { raise "closed" } })

    reply(streamed(id, "Pa"))

    expect { asking.join(2) }.to raise_error(RuntimeError, "closed")
    expect(requested).to eq("kind" => "cancel", "of" => id)

    [streamed(id, "ris"), { id:, kind: "cancelled" }].each { reply(_1) }

    wait_until { subject.exchange(id).nil? }

    expect(seen).to eq(["Pa"])
  end
end
