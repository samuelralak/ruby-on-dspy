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
    reply(id: one["id"], kind: "completed", outputs: {})
    reply(id: requested["id"], kind: "completed", outputs: {})
    expect([first.value, second.value].map(&:kind)).to eq(%w[completed completed])
    waiting.kill
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "admitting a request" do
  include Support::ChannelPeer

  it "lets a request made while serving a callback past a full pool, since Python serves it on the waiting thread" do
    subject = channel(limit: 1)

    calling(subject)
    requested
    nested = calling(subject, within: 4)

    expect(requested).to include("within" => 4)
    reply(id: 2, kind: "completed", outputs: {})
    expect(nested.value.kind).to eq("completed")
  end

  it "waits its fixed bound at most for room, then raises Unavailable without losing the channel" do
    stub_const("DSPyRb::Runtime::Channel::Traffic::ADMISSION", 0.3)

    subject = channel(limit: 1, window: 0.3)

    calling(subject)
    requested

    # Python stays alive, so only the wait for room runs out.
    beating = quietly { 10.times { sleep(0.1).then { alive } } }

    expect { calling(subject).join(2) }
      .to raise_error(DSPyRb::Unavailable, "Python's 1 pool threads stayed busy for 0.3 s")

    expect(subject.lost?).to be(false)
    beating.join(2)
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "cancelling a request" do
  include Support::ChannelPeer

  it "writes the cancel whole though a second interrupt follows the first at once, so Python stops the request" do
    subject = channel
    asking = calling(subject)
    id = requested["id"]

    asking.raise(Timeout::Error, "first")
    asking.raise(Timeout::Error, "second")

    expect(requested).to eq("kind" => "cancel", "of" => id)
    expect { asking.join(2) }.to raise_error(Timeout::Error)
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "losing itself" do
  include Support::ChannelPeer

  it "is lost when a request's window passes with no line from Python: that request and every later one fail" do
    subject = channel(window: 0.2)

    expect { describing(subject).join(2) }.to raise_error(DSPyRb::Unavailable, "Python wrote nothing for 0.2 s")
    expect { describing(subject).value }.to raise_error(DSPyRb::Unavailable)
    expect(losses.size).to eq(1)
  end

  {
    "the end of Python's lines" => -> { replies.last.close },
    "a line that is not the wire's" => -> { reply('{"kind":"described"}') },
    "a line of no kind Python writes" => -> { reply(id: 1, kind: "wave") },
    "a refusal without an id" => -> { reply(kind: "refused", reason: "no request line") }
  }.each do |what, cause|
    it "is lost at #{what}, failing the request in flight at once" do
      subject = channel(window: 30)
      asking = describing(subject)

      requested
      instance_exec(&cause)

      expect { asking.value }.to raise_error(DSPyRb::Unavailable)
      expect([losses.pop(timeout: 5), subject.lost?]).to eq([:lost, true])
    end
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "given a Python that stops reading" do
  include Support::ChannelPeer

  it "is lost once Python reads nothing of a request for the stall bound, however long its window, its Python ended" do
    stub_const("DSPyRb::Runtime::Channel::Writer::STALL", 0.3)

    subject = channel(window: 30)
    big = calling(subject, inputs: { q: "x" * 300_000 })

    expect { big.join(3) }.to raise_error(DSPyRb::Unavailable, "Python read nothing for 0.3 s")
    expect([losses.pop(timeout: 3), subject.lost?]).to eq([:lost, true])
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "keeping a request's window" do
  include Support::ChannelPeer

  it "gives Python thirty alive intervals, so a stall of its GIL or a slow write is not taken for a freeze" do
    expect(described_class::WINDOW).to eq(30 * DSPyRb::Wire::ALIVE_INTERVAL)
  end

  it "starts every open request's window again with any line Python writes, an alive line among them" do
    subject = channel(window: 0.4)
    first = calling(subject)
    second = calling(subject)
    ids = [requested["id"], requested["id"]]

    reply(progress(ids.first))

    4.times do
      sleep 0.25
      alive
    end

    ids.each { reply(id: _1, kind: "completed", outputs: {}) }

    expect([first.value.kind, second.value.kind, subject.lost?]).to eq(["completed", "completed", false])
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "serving a request's callback" do
  include Support::ChannelPeer

  it "keeps a request whose callback Ruby serves for longer than the window while Python writes alive lines" do
    subject = channel(window: 0.3)
    serve = ->(_, _) { sleep(0.8).then { { value: "late but fine" } } }
    asking = quietly { subject.ask(DSPyRb::Wire::CallRequest, serve:, **Support::ChannelPeer::CALL).reply }
    id = requested["id"]

    reply(tool(1, id))
    beating = quietly { 8.times { sleep(0.1).then { alive } } }

    expect(JSON.parse(drained(3))).to include("id" => 1, "kind" => "returned", "value" => "late but fine")
    beating.join(2)
    reply(id:, kind: "completed", outputs: {})
    expect([asking.value.kind, subject.lost?]).to eq(["completed", false])
  end

  it "is lost while Ruby serves a callback when Python writes nothing for a whole window, as a frozen Python does" do
    subject = channel(window: 0.3)
    serve = ->(_, _) { sleep(0.8).then { { value: "too late" } } }
    asking = quietly { replied(subject.ask(DSPyRb::Wire::CallRequest, serve:, **Support::ChannelPeer::CALL)) }

    reply(tool(1, requested["id"]))

    expect { asking.join(3) }.to raise_error(DSPyRb::Unavailable, "Python wrote nothing for 0.3 s")
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "given a listener's stop in a request made within a callback" do
  include Support::ChannelPeer

  it "keeps its error on the outermost request and writes that one's cancel once, while the report runs on" do
    over = RuntimeError.new("over budget")
    go = Queue.new
    raised = Queue.new

    # Stops by the error, then waits, as later listeners may take a while, before raising it.
    report = lambda do |_, &stop|
      stop.call(over)
      go.pop(timeout: 3)
      raised << over
      raise over
    end

    asking, outer = reporting_within(channel, report)

    reply(tool(1, outer))
    nested = requested["id"]

    2.times { reply(progress(nested)) }

    expect(requested.values_at("kind", "of")).to eq(["cancel", outer])

    2.times { go << :go }

    expect(Array.new(2) { requested.values_at("kind", "of", "id") })
      .to eq([["cancel", nested, nil], ["raised", nil, 1]])

    2.times { raised.pop(timeout: 2) }

    reply(id: nested, kind: "cancelled")
    reply(id: outer, kind: "cancelled")

    expect(asking.value.error).to equal(over)
    expect(requests.first.wait_readable(0.3)).to be_nil
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "given a nested request's late raise once the outermost has answered" do
  include Support::ChannelPeer

  it "keeps nothing there, so the outermost's own error stands, and writes no cancel for it" do
    raised = Queue.new

    report = lambda do |_, &stop|
      over = RuntimeError.new("over budget")

      stop.call(over)
      raised << over
      raise over
    end

    asking, outer = reporting_within(channel, report)

    reply(tool(1, outer))
    reply(id: requested["id"], kind: "completed", outputs: {}, running: 1)

    nested = requested.fetch("value")
    error = { ancestry: %w[LMAuthError Exception], message: "no", retryable: false }

    reply(id: outer, kind: "failed", error:)
    answered = asking.value

    reply(progress(nested))
    raised.pop(timeout: 2)

    expect(answered.error).to be_a(DSPyRb::LMAuthError)
    expect(requests.first.wait_readable(0.3)).to be_nil
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "given an interrupt as a nested request's listener's stop is kept" do
  include Support::ChannelPeer

  it "still writes the outermost request's cancel, which the interrupt waits for" do
    subject = channel
    stopping = ->(_, &stop) { stop.call(RuntimeError.new("over budget")) }
    asking, outer = reporting_within(subject, stopping)

    allow(subject.exchange(outer)).to receive(:keep).and_wrap_original do |keep, error|
      keep.call(error).tap { Thread.current.raise(Timeout::Error, "interrupted") }
    end

    reply(tool(1, outer))
    reply(progress(requested["id"]))

    expect(requested).to eq("kind" => "cancel", "of" => outer)

    reply(id: outer, kind: "cancelled")

    expect(asking.value.error.message).to eq("over budget")
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "given a listener's stop in a request of its caller's own" do
  include Support::ChannelPeer

  it "writes that request's cancel at once, while the report runs on, and the caller raises the error after" do
    over = RuntimeError.new("over budget")
    go = Queue.new

    report = lambda do |_, &stop|
      stop.call(over)
      go.pop(timeout: 3)
      raise over
    end

    asking = quietly { channel.ask(DSPyRb::Wire::CallRequest, report:, **Support::ChannelPeer::CALL) }
    id = requested["id"]

    reply(progress(id))

    expect(requested).to eq("kind" => "cancel", "of" => id)

    go << :go

    expect { asking.join(2) }.to raise_error(over)
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "writing and closing" do
  include Support::ChannelPeer

  it "refuses inputs JSON cannot carry before anything is written" do
    expect { channel.ask(DSPyRb::Wire::CallRequest, **Support::ChannelPeer::CALL, inputs: { q: "\xFF".b }) }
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
    expect(Support.line(requests.first)).to be_nil
    expect { describing(subject).value }.to raise_error(DSPyRb::Unavailable)
    expect(losses).to be_empty
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "closed with calls in flight" do
  include Support::ChannelPeer

  it "fails each of them at once, without calling its loss handler" do
    subject = channel(window: 30)
    asking = calling(subject)

    requested
    subject.close

    expect { asking.join(2) }.to raise_error(DSPyRb::Unavailable, "the channel is closed")
    expect(losses).to be_empty
  end
end

RSpec.describe DSPyRb::Runtime::Channel, "when its reader fails" do
  include Support::ChannelPeer

  it "is lost once, and every caller waiting raises an Unavailable of its own at once" do
    subject = channel(window: 30)
    waiting = 2.times.map { calling(subject).tap { requested } }

    allow(DSPyRb::Wire::Described).to receive(:new).and_raise(NoMethodError, "a reader's own fault")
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

RSpec.describe DSPyRb::Runtime::Channel, "given a line that breaks the wire" do
  include Support::ChannelPeer

  it "fails only the request a broken reply names, with Malformed, at once, and goes on" do
    subject = channel(window: 30)
    broken = describing(subject)
    id = requested["id"]

    reply(id:, kind: "described", instruction: 1)

    expect { broken.join(2) }
      .to raise_error(DSPyRb::Malformed, "the reply to request #{id} breaks the wire at instruction")

    asking = describing(subject)

    reply(described(requested["id"], "fine"))
    expect([asking.value.instruction, subject.lost?, losses.size]).to eq(["fine", false, 0])
  end

  it "counts a model call it cannot read as unrecorded, and fails nothing for it" do
    subject = channel
    asking = quietly { subject.ask(DSPyRb::Wire::CallRequest, **Support::ChannelPeer::CALL).spend }
    id = requested["id"]

    reply(id:, kind: "progress", call: { model: "m" })
    reply(id:, kind: "completed", outputs: {}, unrecorded: 1)

    expect([asking.value.unrecorded, asking.value.calls]).to eq([2, []])
  end
end
