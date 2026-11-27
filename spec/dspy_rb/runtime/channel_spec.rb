# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel, "matching replies" do
  include Support::ChannelPeer

  it "gives each reply to its own request, in whatever order they come" do
    subject = channel
    first = describing(subject)
    one = requested
    second = describing(subject)
    two = requested

    reply(described(two["id"], "second"))
    reply(described(one["id"], "first"))

    expect([first.value.instruction, second.value.instruction]).to eq(%w[first second])
  end

  it "keeps at most its limit of calls in Python, while a describe still goes out" do
    subject = channel(limit: 1)
    first = calling(subject)
    one = requested
    second = calling(subject)
    waiting = describing(subject)

    expect(requested["kind"]).to eq("describe")
    expect(requests.first.wait_readable(0.3)).to be_nil
    reply(id: one["id"], kind: "completed", outputs: {}, calls: [])
    reply(id: requested["id"], kind: "completed", outputs: {}, calls: [])
    expect([first.value, second.value].map(&:kind)).to eq(%w[completed completed])
    waiting.kill
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "losing itself" do
  include Support::ChannelPeer

  it "is lost when a reply misses its deadline: that request and every later one raise Unavailable" do
    subject = channel

    expect { subject.ask(DSPyRb::Wire::Describe, deadline: 0.2, predictor: Support::ChannelPeer::PREDICTOR) }
      .to raise_error(DSPyRb::Unavailable, "no reply within 0.2 s")

    expect { describing(subject).value }.to raise_error(DSPyRb::Unavailable)
    expect(losses.size).to eq(1)
  end

  {
    "the end of the replies" => -> { replies.last.close },
    "a line that is not the wire's" => -> { reply('{"kind":"described"}') },
    "a refusal without an id" => -> { reply(kind: "refused", reason: "no request line") }
  }.each do |what, cause|
    it "is lost at #{what}, failing the request in flight at once" do
      subject = channel
      asking = describing(subject, deadline: 30)

      requested
      instance_exec(&cause)

      expect { asking.value }.to raise_error(DSPyRb::Unavailable)
      expect([losses.pop(timeout: 5), subject.lost?]).to eq([:lost, true])
    end
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "writing and closing" do
  include Support::ChannelPeer

  it "refuses inputs JSON cannot carry before anything is written" do
    expect { channel.ask(DSPyRb::Wire::CallRequest, deadline: 5, **Support::ChannelPeer::CALL, inputs: { q: "\xFF".b }) }
      .to raise_error(DSPyRb::Error, /q is not text in UTF-8/)

    expect(requests.first.wait_readable(0.2)).to be_nil
  end

  it "waits up to its grace for the requests in flight, then closes: Python reads the end of its input" do
    subject = channel
    asking = describing(subject)
    id = requested["id"]

    quietly do
      sleep 0.3
      reply(described(id))
    end

    subject.drain(5)
    expect(asking.value.instruction).to eq("d")
    subject.close
    expect(requests.first.gets).to be_nil
    expect { describing(subject).value }.to raise_error(DSPyRb::Unavailable)
    expect(losses).to be_empty
  end
end
