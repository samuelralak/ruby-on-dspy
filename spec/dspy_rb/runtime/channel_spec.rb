# frozen_string_literal: true

RSpec.describe DSPyRb::Runtime::Channel do
  # The spec plays Python.
  let(:requests) { IO.pipe }

  let(:replies) { IO.pipe }

  let(:losses) { Queue.new }

  let(:predictor) do
    {
      kind: "predict",
      fields: [
        { name: "q", role: "input" },
        { name: "a", role: "output" }
      ]
    }
  end

  let(:call) do
    {
      predictor:,
      lm: { host: "task" },
      inputs: { q: "?" }
    }
  end

  def channel(limit: 8)
    described_class.new(reader: replies.first, writer: requests.last, limit:, on_loss: ->(_) { losses << :lost })
  end

  def requested = JSON.parse(requests.first.gets)

  def reply(line)
    replies.last.puts(line.is_a?(String) ? line : JSON.generate(line))
    replies.last.flush
  end

  def described(id, text = "d") = { id:, kind: "described", instruction: text }

  it "gives each reply to its own request, in whatever order they come" do
    subject = channel
    first = quietly { subject.ask(DSPyRb::Wire::Describe, deadline: 5, predictor:) }
    one = requested
    second = quietly { subject.ask(DSPyRb::Wire::Describe, deadline: 5, predictor:) }
    two = requested

    reply(described(two["id"], "second"))
    reply(described(one["id"], "first"))

    expect([first.value.instruction, second.value.instruction]).to eq(%w[first second])
  end

  it "keeps at most its limit of calls in Python, while a describe still goes out" do
    subject = channel(limit: 1)
    first = quietly { subject.ask(DSPyRb::Wire::CallRequest, deadline: 5, **call) }
    one = requested
    second = quietly { subject.ask(DSPyRb::Wire::CallRequest, deadline: 5, **call) }
    describing = quietly { subject.ask(DSPyRb::Wire::Describe, deadline: 5, predictor:) }

    expect(requested["kind"]).to eq("describe")
    expect(requests.first.wait_readable(0.3)).to be_nil
    reply(id: one["id"], kind: "completed", outputs: {}, calls: [])
    two = requested

    reply(id: two["id"], kind: "completed", outputs: {}, calls: [])
    expect([first.value, second.value].map(&:kind)).to eq(%w[completed completed])
    describing.kill
  end

  it "loses itself when a reply misses its deadline: that request and every later one raise Unavailable" do
    subject = channel

    expect { subject.ask(DSPyRb::Wire::Describe, deadline: 0.2, predictor:) }
      .to raise_error(DSPyRb::Unavailable, "no reply within 0.2 s")

    expect { subject.ask(DSPyRb::Wire::Describe, deadline: 5, predictor:) }.to raise_error(DSPyRb::Unavailable)
    expect(losses.size).to eq(1)
  end

  {
    "the end of the replies" => -> { replies.last.close },
    "a line that is not the wire's" => -> { reply('{"kind":"described"}') },
    "a refusal without an id" => -> { reply(kind: "refused", reason: "no request line") }
  }.each do |what, cause|
    it "loses itself at #{what}, failing the request in flight at once" do
      subject = channel
      asking = quietly { subject.ask(DSPyRb::Wire::Describe, deadline: 30, predictor:) }

      requested
      instance_exec(&cause)

      expect { asking.value }.to raise_error(DSPyRb::Unavailable)
      expect(losses.pop(timeout: 5)).to eq(:lost)
      expect(subject.lost?).to be(true)
    end
  end

  it "refuses inputs JSON cannot carry before anything is written" do
    subject = channel

    expect { subject.ask(DSPyRb::Wire::CallRequest, deadline: 5, **call, inputs: { q: "\xFF".b }) }
      .to raise_error(DSPyRb::Error, /q is not text in UTF-8/)

    expect(requests.first.wait_readable(0.2)).to be_nil
  end

  it "waits up to its grace for the requests in flight, then closes: Python reads the end of its input" do
    subject = channel
    asking = quietly { subject.ask(DSPyRb::Wire::Describe, deadline: 5, predictor:) }
    id = requested["id"]

    quietly do
      sleep 0.3
      reply(described(id))
    end

    subject.drain(5)
    expect(asking.value.instruction).to eq("d")
    subject.close
    expect(requests.first.gets).to be_nil
    expect { subject.ask(DSPyRb::Wire::Describe, deadline: 5, predictor:) }.to raise_error(DSPyRb::Unavailable)
    expect(losses).to be_empty
  end
end
