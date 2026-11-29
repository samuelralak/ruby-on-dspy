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
      when "hello" then Support.welcome(request[:id], host: { lms: ["task"], threads: 2, deadline: 30 })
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
end

RSpec.describe "An attached host whose call waits its deadline for a permit, then runs as long" do
  # Silent for nearly twice the welcome's deadline of 0.5 s, as a call that waits out a permit and then runs.
  let(:host) do
    Support::Host.new do |request|
      sleep 0.95 if request[:kind] == "call"

      Support.answer(request)
    end
  end

  around { |example| fresh_python(attach: host.attach, lm: DSPyRb::LM.host(:task), &example) }

  # The slack small, so only twice the deadline keeps the window open.
  before { stub_const("DSPyRb::Runtime::Channel::Deadline::ATTEMPT_SLACK", 0.2) }

  it "keeps the call's window open for both, so its reply arrives" do
    expect(DSPyRb::Predict["question -> answer"].call(question: "?").answer).to eq("ok")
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
