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
