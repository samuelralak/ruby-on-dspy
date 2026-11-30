# frozen_string_literal: true

RSpec.shared_context "with Python asking a request's gates" do
  include Support::ChannelPeer

  # Python asking a gated request's gates of a model call.
  def gate(id, request)
    { id:, kind: "gate", request:, pending: { id: "c#{id}", model: "m", messages: [], settings: {}, n: 1 } }
  end
end

RSpec.describe DSPyRb::Runtime::Channel::Gate, "asking a call's gates" do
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

RSpec.describe DSPyRb::Runtime::Channel::Gate, "bounding its gates' answer" do
  include_context "with Python asking a request's gates"

  it "refuses a call whose gates give no answer within the bound, as a refusal does, and lets their code run on" do
    stub_const("DSPyRb::Runtime::Channel::Gate::BOUND", 0.2)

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
