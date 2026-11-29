# frozen_string_literal: true

RSpec.describe DSPyRb, ".context" do
  include Support::Programs

  around { |example| on_completing_host(example) }

  let(:predictor) { DSPyRb::Predict["question -> answer"] }

  def asked
    Support.calls_asked(completing).map { [_1[:lm], _1[:adapter]] }
  end

  it "sends a context's LM and adapter inside it and in the threads started there, the configured ones after" do
    described_class.context(lm: DSPyRb::LM.host(:other), adapter: DSPyRb::Adapter.json) do
      predictor.call(question: "?")
      Thread.new { predictor.call(question: "?") }.join(Support::WAIT)
    end

    predictor.call(question: "?")

    other = [{ host: "other" }, { kind: "json", options: {} }]

    expect(asked).to eq([other, other, [{ host: "task" }, { kind: "chat", options: {} }]])
  end

  it "reaches every listener in force with each model call, the outer ones too" do
    outer = []
    inner = []

    described_class.context(on_call: ->(call) { outer << call }) do
      predictor.call(question: "?")

      described_class.context(on_call: ->(call) { inner << call }) { predictor.call(question: "?") }
    end

    expect([outer.size, inner.size]).to eq([2, 1])
  end
end

RSpec.describe DSPyRb, ".capture" do
  include Support::Programs

  around { |example| on_completing_host(example) }

  it "runs a job on a pool thread started earlier under its poster's context" do
    predictor = DSPyRb::Predict["question -> answer"]
    jobs = Queue.new
    worker = Thread.new { while (job = jobs.pop(timeout: Support::WAIT)) do job.call end }

    described_class.context(lm: DSPyRb::LM.host(:other)) do
      jobs << described_class.capture { predictor.call(question: "?") }
      jobs << -> { predictor.call(question: "?") }
    end

    jobs << nil
    worker.join(Support::WAIT)

    expect(Support.calls_asked(completing).map { _1[:lm] }).to eq([{ host: "other" }, { host: "task" }])
  end
end
