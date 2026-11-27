# frozen_string_literal: true

require "rbconfig"

RSpec.describe "A spawned Python's lifecycle", :python do
  let(:predictor) { DSPyRb::Predict["question -> answer"] }

  before do
    script(
      { match: "slow", fields: { answer: "late" }, delay: 30 },
      { match: "steady", fields: { answer: "in time" }, delay: 1.5 },
      { match: "long", fields: { answer: "x" * 100_000 } },
      { match: "Hamlet", fields: { answer: "Shakespeare" } }
    )
  end

  it "waits out an idle pipe between requests" do
    expect(predictor.call(question: "Who wrote Hamlet?").answer).to eq("Shakespeare")

    sleep 1.5

    expect(predictor.call(question: "Who wrote Hamlet?").answer).to eq("Shakespeare")
  end

  it "reads a reply longer than a pipe holds, whole" do
    expect(predictor.call(question: "long").answer).to eq("x" * 100_000)
  end

  # A Ruby process of its own, which starts Python and says its pid before the body it is given.
  let(:owner_prelude) do
    <<~RUBY
      require "dspy_rb"
      DSPyRb.configure do |config|
        config.lm = DSPyRb::LM["openai/gpt-4.1-mini", api_base: ENV.fetch("SPEC_API_BASE"), model_type: "chat",
                                                       cache: false, num_retries: 0]
        config.env = { "OPENAI_API_KEY" => "spec-openai-key" }
      end
      $stdout.puts(DSPyRb::Runtime::Registry.current.pid)
      $stdout.flush
    RUBY
  end

  def spawn_owner(body)
    reader, writer = IO.pipe
    environment = { "DSPY_RB_ENVIRONMENT" => Support::ENVIRONMENT, "SPEC_API_BASE" => "#{provider}/v1" }
    lib = File.join(Support::ROOT, "lib")
    pid = Process.spawn(environment, RbConfig.ruby, "-I", lib, "-e", "#{owner_prelude}#{body}", out: writer)

    writer.close
    [pid, Integer(reader.gets)]
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  it "ends at once when its owner is killed, though a call is in flight" do
    owner, python = spawn_owner('DSPyRb::Predict["question -> answer"].call(question: "slow")')

    wait_until { recorded.any? }

    Process.kill("KILL", owner)
    Process.wait(owner)

    expect { wait_until(5) { !running?(python) } }.not_to raise_error
  end

  it "waits at exit for the calls in flight, then stops its Python" do
    owner, python = spawn_owner(<<~RUBY)
      Thread.new { DSPyRb::Predict["question -> answer"].call(question: "steady") }
      sleep 0.5
    RUBY

    wait_until { recorded.any? }

    asked = now

    Process.wait(owner)

    expect(now - asked).to be > 1
    expect { wait_until(5) { !running?(python) } }.not_to raise_error
  end

  it "answers a call in flight at once when its Python is lost, then starts another" do
    lost = DSPyRb::Runtime::Registry.current.pid
    call = quietly { predictor.call(question: "slow") }

    wait_until { recorded.any? }

    killed = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    Process.kill("KILL", lost)

    expect { call.join(10) }.to raise_error(DSPyRb::Unavailable, /the Python process ended/)
    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - killed).to be < 2
    expect(predictor.call(question: "Who wrote Hamlet?").answer).to eq("Shakespeare")
    expect(DSPyRb::Runtime::Registry.current.pid).not_to eq(lost)
    expect { wait_until(2) { !running?(lost) } }.not_to raise_error
  end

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
    _, status = Process.wait2(worker)

    expect(status).to be_success
    expect(report[:answer]).to eq("Shakespeare")
    expect(report[:pid]).not_to eq(parent)
    expect(DSPyRb::Runtime::Registry.current.pid).to eq(parent)
    expect(predictor.call(question: "Who wrote Hamlet?").answer).to eq("Shakespeare")
  end
end
