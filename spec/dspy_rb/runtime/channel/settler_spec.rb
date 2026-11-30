# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Settler, "settling an answered request" do
  include Support::Settling

  it "frees its slot and forgets it" do
    exchange = admitted

    completed(exchange)
    settler.settle(exchange)

    expect([traffic[7], slot_free?]).to eq([nil, true])
  end

  it "frees its slot though calls still run at its reply, and follows it until the last arrives" do
    seen = Queue.new
    exchange = admitted(report: ->(call, _root) { seen << call.model })

    completed(exchange, running: 1)
    settler.settle(exchange)

    expect([traffic[7], slot_free?]).to eq([exchange, true])

    exchange.deliver(DSPyRb::Wire::Progress.new(id: 7, call: Support.model_call({}).merge(model: "late")))

    expect(seen.pop(timeout: 2)).to eq("late")
    expect { wait_until(2) { traffic[7].nil? } }.not_to raise_error
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Settler, "settling a request its caller left" do
  include Support::Settling

  it "cancels one written to Python, holding its slot until Python's reply" do
    exchange = admitted

    settler.settle(exchange)

    expect(requested).to eq("kind" => "cancel", "of" => 7)
    expect([exchange.stopped?, slot_free?]).to eq([true, false])

    exchange.deliver(DSPyRb::Wire::Cancelled.new(id: 7))

    expect { wait_until(2) { traffic[7].nil? } }.not_to raise_error
    expect(slot_free?).to be(true)
  end

  it "drops one never written, or one on a lost channel, writing no cancel" do
    settler.settle(admitted(written: false))

    expect([traffic[7], slot_free?]).to eq([nil, true])

    lines.lose("the Python process ended")
    settler.settle(admitted)

    expect([traffic[7], slot_free?, drained(0.3)]).to eq([nil, true, ""])
  end
end

RSpec.shared_context "with calls its gates let go" do
  include Support::Settling

  let(:seen) { Queue.new }

  let(:exchange) { admitted(report: ->(call, _root) { seen << [call.id, call.outcome] }) }

  def pending(id)
    DSPyRb::PendingCall.new(id:, model: "m", messages: [], settings: {}, n: 1)
  end

  def arrived(id, **call)
    exchange.deliver(DSPyRb::Wire::Progress.new(id: 7, call: Support.model_call({}).merge(id:, **call)))
  end

  def taken
    Array.new(seen.size) { seen.pop }
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Settler, "settling a request whose gates let calls go" do
  include_context "with calls its gates let go"

  it "reports each that never arrived unsent, on a thread of its own, once its reply ends it, and one after at once" do
    %w[sent left].each { exchange.reporter.admit(pending(_1)) }

    arrived("sent")
    completed(exchange)
    settler.settle(exchange)

    expect { wait_until(2) { traffic[7].nil? } }.not_to raise_error

    exchange.reporter.admit(pending("after"))

    expect(taken).to eq([%w[sent completed], %w[left unsent], %w[after unsent]])
    expect(exchange.spend.calls.map(&:id)).to eq(["sent"])
  end

  it "reports one with calls still running at its reply only once the last of them has arrived" do
    %w[late left].each { exchange.reporter.admit(pending(_1)) }

    completed(exchange, running: 1)
    settler.settle(exchange)

    expect(taken).to be_empty

    arrived("late")

    expect { wait_until(2) { traffic[7].nil? } }.not_to raise_error
    expect(taken).to eq([%w[late completed], %w[left unsent]])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Settler, "settling a request its caller left, whose gates let a call go" do
  include_context "with calls its gates let go"

  it "reports it unsent once Python's reply comes" do
    exchange.reporter.admit(pending("left"))
    settler.settle(exchange)
    exchange.deliver(DSPyRb::Wire::Cancelled.new(id: 7))

    expect { wait_until(2) { traffic[7].nil? } }.not_to raise_error
    expect(taken).to eq([%w[left unsent]])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Settler, "settling a request as its caller's Timeout lands" do
  include_context "with calls its gates let go"

  # Takes each call slowly, noting whether on the caller's thread, so a Timeout reaching the reports would land.
  let(:exchange) do
    asker = Thread.current

    slow = lambda do |call, _root|
      seen << [call.id, call.outcome, Thread.current == asker]
      sleep 0.3
    end

    admitted(report: slow)
  end

  it "returns at once, and reports each call its gates let go that never went once, off the caller's thread" do
    %w[a b c].each { exchange.reporter.admit(pending(_1)) }

    completed(exchange)

    expect { Timeout.timeout(0.1) { settler.settle(exchange) } }.not_to raise_error
    expect { wait_until(3) { seen.size == 3 } }.not_to raise_error
    expect(taken).to eq([["a", "unsent", false], ["b", "unsent", false], ["c", "unsent", false]])
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Settler, "settling a request whose calls cannot all be told apart" do
  include_context "with calls its gates let go"

  before { exchange.reporter.admit(pending("left")) }

  it "reports none unsent when its reply counts a call unrecorded" do
    completed(exchange, unrecorded: 1)
    settler.settle(exchange)

    expect(taken).to be_empty
  end

  it "reports none unsent when a call arrived unread" do
    exchange.deliver(DSPyRb::Wire::Progress.new(id: 7))
    completed(exchange)
    settler.settle(exchange)

    expect(taken).to be_empty
  end

  it "reports none unsent when a call still running at its reply never arrives within the follow" do
    stub_const("DSPyRb::Runtime::Channel::Settler::FOLLOW", 0.2)

    completed(exchange, running: 1)
    settler.settle(exchange)

    expect { wait_until(2) { traffic[7].nil? } }.not_to raise_error
    expect(taken).to be_empty
  end
end
