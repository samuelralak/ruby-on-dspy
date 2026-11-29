# frozen_string_literal: true

RSpec.describe "A spawned Python's pipes", :python do
  include Support::Owners

  it "waits out an idle pipe between requests" do
    expect(predictor.call(question: "Who wrote Hamlet?").answer).to eq("Shakespeare")

    sleep 1.5

    expect(predictor.call(question: "Who wrote Hamlet?").answer).to eq("Shakespeare")
  end

  it "reads a reply longer than a pipe holds, whole" do
    expect(predictor.call(question: "long").answer).to eq("x" * 100_000)
  end
end

RSpec.describe "A spawned Python's owner", :python do
  include Support::Owners

  it "ends at once when its owner is killed, though a call is in flight" do
    owner, python = spawn_owner('DSPyRb::Predict["question -> answer"].call(question: "slow")')

    wait_until { recorded.any? }

    Process.kill("KILL", owner)
    Support.exited(owner)

    expect { wait_until(5) { !running?(python) } }.not_to raise_error
  end

  it "waits at exit for the calls in flight, then stops its Python" do
    owner, python = spawn_owner(<<~RUBY)
      Thread.new { DSPyRb::Predict["question -> answer"].call(question: "steady") }
      sleep 0.5
    RUBY

    wait_until { recorded.any? }

    asked = now

    Support.exited(owner, 30)

    expect(now - asked).to be > 1
    expect { wait_until(5) { !running?(python) } }.not_to raise_error
  end
end

RSpec.describe "A spawned Python lost", :python do
  include Support::Owners

  it "answers a call in flight at once, then starts another" do
    lost = DSPyRb::Runtime::Registry.current.pid
    call = quietly { predictor.call(question: "slow") }

    wait_until { recorded.any? }

    killed = now

    Process.kill("KILL", lost)

    expect { call.join(10) }.to raise_error(DSPyRb::Unavailable, /the Python process ended/)
    expect(now - killed).to be < 2
    expect(predictor.call(question: "Who wrote Hamlet?").answer).to eq("Shakespeare")
    expect(DSPyRb::Runtime::Registry.current.pid).not_to eq(lost)
    expect { wait_until(2) { !running?(lost) } }.not_to raise_error
  end
end

RSpec.describe "A spawned Python whose provider asks for a wait longer than the window", :python do
  include Support::Owners

  # Three of Python's alive intervals, so the provider's wait outlasts two windows.
  before { stub_const("DSPyRb::Runtime::Channel::WINDOW", 3) }

  it "waits as long as DSPy does, Python's alive lines keeping the call, and gives DSPy's answer" do
    script({ match: "Retry", status: 429, retry_after: 7, once: true }, { match: "Retry", text: "Paris." })
    started = now

    expect(Support.openai(num_retries: 1).call("Retry after a wait?")).to eq(["Paris."])
    expect(now - started).to be > 7
  end
end

RSpec.describe "A spawned Python that freezes", :python do
  include Support::Owners

  before { stub_const("DSPyRb::Runtime::Channel::WINDOW", 3) }

  it "is lost once it writes nothing for a whole window, though a call is open in it" do
    python = DSPyRb::Runtime::Registry.current.pid
    call = quietly { predictor.call(question: "slow") }

    wait_until { recorded.any? }

    Process.kill("STOP", python)
    stopped = now

    expect { call.join(10) }.to raise_error(DSPyRb::Unavailable, "Python wrote nothing for 3 s")
    expect(now - stopped).to be_between(1.5, 5)
  ensure
    Process.kill("CONT", python) if python && running?(python)
  end
end

RSpec.describe "A spawned Python and a Timeout landing mid-write", :python do
  include Support::Owners

  it "writes the line whole first, then lets the Timeout through, and the same Python goes on" do
    python = DSPyRb::Runtime::Registry.current.pid
    long = DSPyRb::Predict["question -> answer", instructions: "x" * 2_000_000]
    started = now

    # Stopped, it reads nothing, so the Timeout lands while the line is part-written; it reads on once continued.
    Process.kill("STOP", python)

    quietly { sleep(0.5).then { Process.kill("CONT", python) } }

    expect { Timeout.timeout(0.1) { long.call(question: "Who wrote Hamlet?") } }.to raise_error(Timeout::Error)
    expect(now - started).to be > 0.4
    expect(predictor.call(question: "Who wrote Hamlet?").answer).to eq("Shakespeare")
    expect(DSPyRb::Runtime::Registry.current.pid).to eq(python)

    # The cancelled call's reply is waited for, so no model call is cut short as the spec ends.
    DSPyRb::Runtime::Registry.shutdown(Support::WAIT)
  ensure
    Process.kill("CONT", python) if python && running?(python)
  end
end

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

RSpec.describe "A spawned Python and fork", :python do
  include Support::Owners

  it "gives a forked worker its own Python, and leaves the parent's running" do
    parent = DSPyRb::Runtime::Registry.current.pid
    reader, writer = IO.pipe

    worker = fork do
      reader.close
      answer = predictor.call(question: "Who wrote Hamlet?").answer

      writer.puts(JSON.generate(pid: DSPyRb::Runtime::Registry.current.pid, answer:))
      writer.close
    end

    writer.close

    # A worker stuck on its parent's Python would wait out a call's whole deadline; it is ended by its pid instead.
    Process.kill("KILL", worker) unless reader.wait_readable(30)
    report = JSON.parse(reader.read.then { _1.empty? ? "{}" : _1 }, symbolize_names: true)

    expect(Support.exited(worker)).to be_success
    expect([report[:answer], report[:pid] == parent]).to eq(["Shakespeare", false])
    expect(DSPyRb::Runtime::Registry.current.pid).to eq(parent)
    expect(predictor.call(question: "Who wrote Hamlet?").answer).to eq("Shakespeare")
  end
end
