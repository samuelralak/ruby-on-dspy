# frozen_string_literal: true

RSpec.describe DSPyRb::Execution::Context, "serving a callback" do
  let(:host) { Support.calling_back_host }

  around { |example| fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task), &example) }

  def asked(serve)
    fields = { predictor: Support::ChannelPeer::PREDICTOR, lm: DSPyRb::LM.host(:task).description, inputs: { q: "?" } }

    described_class.ask(DSPyRb::Wire::CallRequest, serve:, **fields)
  end

  it "runs the Ruby code under the context its request was asked in, under that callback, outside any program" do
    seen = []
    program = described_class.current.new(collector: DSPyRb::Execution::Collector.new({}))
    serve = ->(_) { "Paris".tap { seen << described_class.current } }

    exchange = described_class.within(program) { DSPyRb.context(lm: DSPyRb::LM.host(:special)) { asked(serve) } }

    expect(exchange.reply.outputs).to eq(answer: "Paris")
    expect([seen.first.lm.description, seen.first.callback.class, seen.first.collector])
      .to eq([DSPyRb::Wire::HostLM.new(host: "special"), DSPyRb::Runtime::Channel::Callback, nil])
  end

  it "sends a predictor called in the Ruby code on its callback's channel, naming the callback" do
    serve = ->(_) { DSPyRb::Predict["question -> answer"].call(question: "inner").answer }

    expect(asked(serve).reply.outputs).to eq(answer: "ok")
    expect(Support.calls_asked(host).map { _1[:within] }).to eq([nil, 102])
  end
end

RSpec.describe DSPyRb::Execution::Context, "answering a callback" do
  let(:host) { Support.calling_back_host }

  around { |example| fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task), &example) }

  def asked(serve)
    fields = { predictor: Support::ChannelPeer::PREDICTOR, lm: DSPyRb::LM.host(:task).description, inputs: { q: "?" } }

    described_class.ask(DSPyRb::Wire::CallRequest, serve:, **fields)
  end

  it "answers with a Prediction's outputs and any other value as itself, as DSPy takes a tool's or a metric's" do
    asked(->(_) { DSPyRb::Prediction[verdict: "sunny"] })
    asked(->(_) { "Paris" })

    answered = host.requests.size.times.map { host.requests.pop }.select { _1[:kind] == "returned" }

    expect(answered.map { _1.slice(:value, :prediction) })
      .to eq([{ prediction: { verdict: "sunny" } }, { value: "Paris" }])
  end
end

RSpec.describe DSPyRb::Execution::Context, "serving a callback that describes" do
  let(:host) { Support.calling_back_host }

  around { |example| fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task), &example) }

  def asked(serve)
    fields = { predictor: Support::ChannelPeer::PREDICTOR, lm: DSPyRb::LM.host(:task).description, inputs: { q: "?" } }

    described_class.ask(DSPyRb::Wire::CallRequest, serve:, **fields)
  end

  it "sends a describe from the Ruby code on its callback's channel, naming no callback, which Python reads inline" do
    serve = ->(_) { DSPyRb::Predict["question -> answer"].instruction }

    expect(asked(serve).reply.outputs).to eq(answer: "Described by the host.")

    described = host.requests.size.times.map { host.requests.pop }.select { _1[:kind] == "describe" }

    expect(described).to all(exclude(:within))
  end
end

RSpec.describe DSPyRb::Execution::Context, "forked while serving a callback" do
  let(:host) { Support.calling_back_host }

  around { |example| fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task), &example) }

  def asked(serve)
    fields = { predictor: Support::ChannelPeer::PREDICTOR, lm: DSPyRb::LM.host(:task).description, inputs: { q: "?" } }

    described_class.ask(DSPyRb::Wire::CallRequest, serve:, **fields)
  end

  it "leaves a child forked in the Ruby code unable to reach its parent's Python" do
    reader, writer = IO.pipe

    serve = lambda do |_|
      child = fork { writer.puts(child_call) }

      Process.kill("KILL", child) unless reader.wait_readable(10)
      Process.wait(child)
      "parent"
    end

    expect(asked(serve).reply.outputs).to eq(answer: "parent")
    expect(Support.line(reader).chomp).to eq("DSPyRb::Unavailable: #{DSPyRb::Runtime::Channel::FORGOTTEN}")
    expect(Support.calls_asked(host).size).to eq(1)
  end

  def child_call
    DSPyRb::Predict["question -> answer"].call(question: "?").answer
  rescue DSPyRb::Error => e
    "#{e.class}: #{e.message}"
  end
end

RSpec.describe DSPyRb::Execution::Context, "serving a callback of a Python since lost" do
  include Support::ChannelPeer
  include Support::PlayedHosts

  around { |example| on_completing_host(example) }

  it "raises Unavailable for a request the Ruby code makes, which never reaches the Python serving now" do
    go = Queue.new
    met = Queue.new

    handler = lambda do |_|
      go.pop(timeout: 3)
      DSPyRb::Predict["question -> answer"].call(question: "?")
    rescue DSPyRb::Error => e
      met << e
      "dropped"
    end

    serve = DSPyRb::Execution::Context.serving(handler)
    old = channel

    quietly { old.ask(DSPyRb::Wire::CallRequest, serve:, **Support::ChannelPeer::CALL) }

    reply(tool(1, requested["id"]))
    sleep 0.1
    replies.last.close
    go << :go

    expect(met.pop(timeout: 3)).to be_a(DSPyRb::Unavailable)
    expect(Support.calls_asked(completing)).to be_empty
  end
end

RSpec.describe DSPyRb::Execution::Context, "running a callback's Ruby code on the asker's fiber storage" do
  it "passes a throw from the code on to a catch outside it, as the callback's refusal needs" do
    serve = described_class.serving(->(_message) { throw(:unserved, :thrown) })

    expect(catch(:unserved) { serve.call(nil, nil) }).to eq(:thrown)
  end
end
