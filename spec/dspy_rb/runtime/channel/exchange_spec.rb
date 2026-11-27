# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel::Exchange, "cancelled" do
  include Support::ChannelPeer

  it "writes cancel after its request when its caller stops waiting, and holds its slot until the reply" do
    subject = channel(limit: 1)
    asking = calling(subject)
    id = requested["id"]

    asking.kill

    expect(requested_within).to eq("kind" => "cancel", "of" => id)

    waiting = calling(subject)

    expect(requests.first.wait_readable(0.3)).to be_nil
    reply(id:, kind: "cancelled")
    reply(id: requested_within["id"], kind: "completed", outputs: {})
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
end
