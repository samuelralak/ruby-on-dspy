# frozen_string_literal: true

RSpec.describe "An attached host and a Timeout landing mid-write" do
  let(:held) { Queue.new }

  # A host that stops reading while it answers a call asking "hold", until the spec lets it go on.
  let(:host) do
    Support::Host.new(
      lambda do |request|
        held.pop(timeout: 5) if request.dig(:inputs, :question) == "hold"

        case request[:kind]
        when "hello" then Support.welcome(request[:id], host: { lms: ["task"], threads: 2 })
        when "cancel" then nil
        else Support.answer(request)
        end
      end
    )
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

RSpec.describe "A Python host whose LM's own callback stops a call as it starts" do
  include Support::PythonHost

  it "gives back the stopped call's slot, so the next call on its one thread answers" do
    predictor = DSPyRb::Predict["question -> answer"]

    Support.script({ text: "[[ ## answer ## ]]\nParis\n\n[[ ## completed ## ]]" })

    expect { predictor.call(question: "?") }.to raise_error(DSPyRb::Stopped)
    expect(predictor.call(question: "?").answer).to eq("Paris")
  end

  it "counts nothing for the call it stopped, which was never sent, so Ruby follows nothing past the reply" do
    sent = Support.recorded.size

    expect { DSPyRb::Predict["question -> answer"].call(question: "?") }.to raise_error(DSPyRb::Stopped) do |stopped|
      expect([stopped.spend.unrecorded, stopped.spend.running, Support.recorded.size - sent]).to eq([0, 0, 0])
    end
  end

  it "counts nothing for a direct call it stopped either" do
    sent = Support.recorded.size

    expect { DSPyRb::LM.host(:task).call("Hi") }.to raise_error(DSPyRb::Stopped) do |stopped|
      expect([stopped.spend.unrecorded, stopped.spend.running, Support.recorded.size - sent]).to eq([0, 0, 0])
    end
  end
end

RSpec.describe "A Python host of one thread whose LM's own callback runs DSPy as each call starts",
               host_script: "guarding_host" do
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

  before { Support.script({ text: "[[ ## answer ## ]]\nParis\n\n[[ ## completed ## ]]", delay: 1 }) }

  it "counts the other row's call running and follows it to its end, then the host falls silent and shuts at once" do
    heard = Queue.new
    late = Queue.new

    allow_any_instance_of(DSPyRb::Runtime::Channel).to receive(:heard).and_wrap_original do |original|
      heard << :line
      original.call
    end

    devset = Array.new(2) { DSPyRb::Example[question: "Q#{_1}?", answer: "Paris"].with_inputs(:question) }
    evaluate = DSPyRb::Evaluate[devset:, metric: DSPyRb::Metric.answer_exact_match, num_threads: 2]

    DSPyRb.context(on_call: ->(call) { late << call.outcome }) do
      expect { evaluate.call(DSPyRb::Predict["question -> answer"]) }.to raise_error(DSPyRb::Stopped) do |stopped|
        expect([stopped.spend.unrecorded, stopped.spend.running]).to eq([0, 1])
      end
    end

    # The late call's end, then two and a half of Python's alive intervals.
    expect(late.pop(timeout: 5)).to eq("completed")
    sleep 0.5
    heard.clear
    sleep 2.5
    idle = heard.size
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    DSPyRb::Runtime::Registry.shutdown

    expect([idle, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started < 5]).to eq([0, true])
  end
end

RSpec.describe "A Python host whose late call's facts cannot be read",
               host_script: "unreadable_host",
               host_threads: 4 do
  include Support::PythonHost

  before { Support.script({ text: "[[ ## answer ## ]]\nParis\n\n[[ ## completed ## ]]", delay: 1 }) }

  it "ends Ruby's follow of it as it ends, so a shutdown waits for nothing" do
    devset = Array.new(2) { DSPyRb::Example[question: "Q#{_1}?", answer: "Paris"].with_inputs(:question) }
    evaluate = DSPyRb::Evaluate[devset:, metric: DSPyRb::Metric.answer_exact_match, num_threads: 2]

    expect { evaluate.call(DSPyRb::Predict["question -> answer"]) }.to raise_error(DSPyRb::Stopped) do |stopped|
      expect([stopped.spend.unrecorded, stopped.spend.running]).to eq([0, 1])
    end

    # Past the late call's end.
    sleep 1.5
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    DSPyRb::Runtime::Registry.shutdown

    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 5
  end
end
