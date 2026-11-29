# frozen_string_literal: true

RSpec.describe "An attached host and a Timeout landing mid-write" do
  let(:held) { Queue.new }

  # A host that stops reading while it answers a call asking "hold", until the spec lets it go on.
  let(:host) do
    Support::Host.new do |request|
      held.pop(timeout: 5) if request.dig(:inputs, :question) == "hold"

      case request[:kind]
      when "hello" then Support.welcome(request[:id], host: { lms: ["task"], threads: 2 })
      when "cancel" then nil
      else Support.answer(request)
      end
    end
  end

  around { |example| fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task), &example) }

  it "writes the line whole first, then lets the Timeout through, and the host's channel goes on" do
    predictor = DSPyRb::Predict["question -> answer"]
    holding = quietly { predictor.call(question: "hold") }

    wait_until { host.requests.size >= 2 }

    quietly { sleep(0.5).then { held << :go } }

    long = DSPyRb::Predict["question -> answer", instructions: "x" * 2_000_000]

    expect { Timeout.timeout(0.1) { long.call(question: "?") } }.to raise_error(Timeout::Error)
    expect([holding.value.answer, predictor.call(question: "?").answer]).to eq(%w[ok ok])
  end
end

RSpec.describe "A Python host whose permit a stop keeps" do
  include Support::PythonHost

  it "fails each later call with NoPermit naming both causes, within Ruby's window, and keeps the host" do
    predictor = DSPyRb::Predict["question -> answer"]
    no_permit = /\ANoPermit: no permit .* within the host's deadline of 1 s: every permit was busy .* a stop kept one; /

    expect { predictor.call(question: "?") }.to raise_error(DSPyRb::Stopped)
    expect { predictor.call(question: "?") }.to raise_error(DSPyRb::DSPyError, no_permit)
    expect { predictor.call(question: "?") }.to raise_error(DSPyRb::DSPyError, no_permit)
  end

  it "counts the call its stop left open unrecorded, none running, so Ruby follows nothing past the reply" do
    expect { DSPyRb::Predict["question -> answer"].call(question: "?") }.to raise_error(DSPyRb::Stopped) do |stopped|
      expect([stopped.spend.unrecorded, stopped.spend.running]).to eq([1, 0])
    end
  end

  it "counts a direct call its stop left open unrecorded too, though no module ends around it" do
    expect { DSPyRb::LM.host(:task).call("Hi") }.to raise_error(DSPyRb::Stopped) do |stopped|
      expect([stopped.spend.unrecorded, stopped.spend.running]).to eq([1, 0])
    end
  end
end

RSpec.describe "A Python host whose LM's own callback runs DSPy as each call starts",
               host_script: "guarding_host",
               host_threads: 2 do
  include Support::PythonHost

  before { Support.script({ text: "[[ ## answer ## ]]\nParis\n\n[[ ## completed ## ]]" }) }

  let(:predictor) { DSPyRb::Predict["question -> answer"] }

  it "records the call a guard call is made in, after the guard call, and gives both to on_call" do
    heard = []

    prediction = DSPyRb.context(lm: DSPyRb::LM.host(:guarded), on_call: ->(call) { heard << call.model }) do
      predictor.call(question: "Capital of France?")
    end

    both = %w[openai/gpt-4.1-nano openai/gpt-4.1-mini]

    expect([prediction.answer, prediction.spend.calls.map(&:model), heard]).to eq(["Paris", both, both])
    expect([prediction.spend.unrecorded, prediction.spend.running]).to eq([0, 0])
  end

  it "records the call a plain module is run in" do
    prediction = DSPyRb.context(lm: DSPyRb::LM.host(:screened)) { predictor.call(question: "Capital of France?") }

    expect([prediction.answer, prediction.spend.calls.map(&:model), prediction.spend.unrecorded])
      .to eq(["Paris", %w[openai/gpt-4.1-mini], 0])
  end

  it "records a direct call a plain module is run in, though DSPy has no call active around it" do
    program = Class.new(DSPyRb::Module) do
      define_method(:forward) { |prompt:| DSPyRb::Prediction[text: DSPyRb::LM.host(:screened).call(prompt).first] }
    end

    spend = program.new.call(prompt: "Capital of France?").spend

    expect([spend.calls.map(&:model), spend.unrecorded]).to eq([%w[openai/gpt-4.1-mini], 0])
  end
end

RSpec.describe "A Python host whose stop an evaluate's worker thread raises", host_threads: 4 do
  include Support::PythonHost

  it "counts the call left open unrecorded, so the host's Python falls silent and a shutdown waits for nothing" do
    heard = Queue.new

    allow_any_instance_of(DSPyRb::Runtime::Channel).to receive(:heard).and_wrap_original do |original|
      heard << :line
      original.call
    end

    devset = Array.new(2) { DSPyRb::Example[question: "Q#{_1}?", answer: "Paris"].with_inputs(:question) }
    evaluate = DSPyRb::Evaluate[devset:, metric: DSPyRb::Metric.answer_exact_match, num_threads: 2]

    expect { evaluate.call(DSPyRb::Predict["question -> answer"]) }.to raise_error(DSPyRb::Stopped) do |stopped|
      expect(stopped.spend.unrecorded).to eq(1)
    end

    # Past the other row's call, which runs on; then two and a half of Python's alive intervals.
    sleep 1
    heard.clear
    sleep 2.5
    idle = heard.size
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    DSPyRb::Runtime::Registry.shutdown

    expect([idle, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started < 5]).to eq([0, true])
  end
end
