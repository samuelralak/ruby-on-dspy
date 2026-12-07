# frozen_string_literal: true

require "pp"

RSpec.describe DSPyRb::Wire::Public do
  let(:pending) { DSPyRb::PendingCall.new(id: "p", model: "m", messages: [], settings: {}, n: 1) }

  it "prints each message the gem names at its top by that name, however printed, in a Spend too" do
    messages = [
      DSPyRb::Adapter.chat,
      pending,
      pending.unsent,
      DSPyRb::StreamResponse.new(signature_field_name: "answer", chunk: "Hi", is_last_chunk: true),
      DSPyRb::StatusMessage.new(message: "Searching")
    ]
    names = %w[Adapter PendingCall Call StreamResponse StatusMessage].map { "#<DSPyRb::#{_1} " }

    expect(messages.map { _1.inspect[/\A#<\S+ /] }).to eq(names)
    expect(messages.map { _1.pretty_inspect[/\A#<\S+ /] }).to eq(names)
    expect(DSPyRb::Spend.new(calls: [pending.unsent]).inspect).to start_with("#<DSPyRb::Spend calls=[#<DSPyRb::Call ")
    expect(pending.class.name).to eq("DSPyRb::Wire::PendingCall")
  end

  it "leaves the wire's own messages by the wire's names, inside a public one too" do
    expect(pending.inspect).to include(" settings=#<DSPyRb::Wire::Settings ")
  end
end

RSpec.describe DSPyRb::Wire::Public, "for each message the gem names at its top" do
  it "is included in every one" do
    named = DSPyRb.constants.map { DSPyRb.const_get(_1) }.select { _1.is_a?(Class) && _1 < DSPyRb::Wire::Shape }

    expect(named).to include(DSPyRb::Call, DSPyRb::Adapter)
    expect(named.reject { _1 < described_class }).to eq([])
  end
end
