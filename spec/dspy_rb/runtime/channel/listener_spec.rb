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
