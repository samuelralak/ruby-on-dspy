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

RSpec.describe DSPyRb::Runtime::Channel, "closed with calls in flight" do
  include Support::ChannelPeer

  it "fails each of them at once, without calling its loss handler" do
    subject = channel
    asking = calling(subject, deadline: 30)

    requested
    subject.close

    expect { asking.join(2) }.to raise_error(DSPyRb::Unavailable, "the channel is closed")
    expect(losses).to be_empty
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "when its reply reader fails" do
  include Support::ChannelPeer

  it "is lost once, and every caller waiting raises an Unavailable of its own at once" do
    subject = channel
    waiting = 2.times.map { calling(subject, deadline: 30).tap { requested } }

    allow(DSPyRb::Wire).to receive(:read).and_raise(NoMethodError, "a reader's own fault")
    reply(described(1))

    errors = waiting.map do |thread|
      thread.join(2)
    rescue DSPyRb::Unavailable => e
      e
    end

    expect(errors.map(&:class)).to eq([DSPyRb::Unavailable, DSPyRb::Unavailable])
    expect(errors.first).not_to equal(errors.last)
    expect([losses.size, errors.first.message]).to eq([1, "the reply reader failed (NoMethodError)"])
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "given a reply that breaks the wire" do
  include Support::ChannelPeer

  it "fails only the request it names, at once, and goes on" do
    subject = channel
    broken = describing(subject, deadline: 30)
    id = requested["id"]

    reply(id:, kind: "described", instruction: 1)

    expect { broken.join(2) }
      .to raise_error(DSPyRb::Wire::Invalid, "the reply to request #{id} breaks the wire at instruction")

    asking = describing(subject)

    reply(described(requested["id"], "fine"))
    expect([asking.value.instruction, subject.lost?, losses.size]).to eq(["fine", false, 0])
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "interrupted as it writes" do
  include Support::ChannelPeer

  it "writes a whole line though a Timeout fires mid-write, then raises it" do
    subject = channel
    long = Support::ChannelPeer::PREDICTOR.merge(instructions: "x" * 300_000)
    asking = quietly { Timeout.timeout(0.2) { subject.ask(DSPyRb::Wire::Describe, deadline: 30, predictor: long) } }

    sleep 0.5

    expect(JSON.parse(drained(5)).dig("predictor", "instructions").size).to eq(300_000)
    expect { asking.join(5) }.to raise_error(Timeout::Error)
  end
end
