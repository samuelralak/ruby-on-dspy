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

RSpec.describe "A spawned Python and a write cut short", :python do
  include Support::Owners

  it "never reads half a line: a Timeout mid-write either leaves the line whole or ends that Python for another" do
    long = DSPyRb::Predict["question -> answer", instructions: "x" * 2_000_000]

    3.times do
      Timeout.timeout(0.01) { long.call(question: "Who wrote Hamlet?") }
    rescue Timeout::Error
      next
    end

    expect(predictor.call(question: "Who wrote Hamlet?").answer).to eq("Shakespeare")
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
