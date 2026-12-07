# frozen_string_literal: true

require "async"

RSpec.describe DSPyRb, ".streamify", :one_python do
  include Support::Streaming

  it "gives the block DSPy's pieces in order on the caller's thread, and returns the Prediction with its spend" do
    script({ fields: { answer: Support::Streaming::ANSWER } })
    seen = []
    prediction = answering.call(question: "Where is my refund?") { seen << [_1, Thread.current] }
    pieces = seen.map(&:first)

    expect([pieces.map(&:chunk).join, pieces.map(&:last_chunk?), seen.map(&:last).uniq])
      .to eq([Support::Streaming::ANSWER, [*Array.new(pieces.size - 1, false), true], [Thread.current]])
    expect([prediction.answer, prediction.spend.calls.map(&:outcome), JSON.parse(recorded.last["body"])["stream"]])
      .to eq([Support::Streaming::ANSWER, ["completed"], true])
  end

  it "streams a ChainOfThought's fields, and a ReAct's thoughts with DSPy's status at each tool, its tools called" do
    script({ fields: { reasoning: "It left on Monday." } })
    listeners = %w[reasoning answer].map { DSPyRb::StreamListener[_1] }
    fields = []

    DSPyRb.streamify(DSPyRb::ChainOfThought["question -> answer"], stream_listeners: listeners)
          .call(question: "?") { |value| fields << value.signature_field_name }

    script(*turns)
    seen = []
    result = acting.call(question: "Weather?") { seen << (_1.is_a?(DSPyRb::StatusMessage) ? _1.message : _1.class) }

    expect([fields.uniq, result.answer, seen.uniq.first(2)])
      .to eq([%w[reasoning answer], "Sunny", [DSPyRb::StreamResponse, "Calling tool lookup..."]])
    expect(seen.uniq[2]).to start_with("Tool calling finished!")
  end
end

RSpec.describe DSPyRb, ".streamify, stopped by its block", :one_python do
  include Support::Streaming

  # A ReAct streamed under on_call, each piece kept, then given to the block.
  def stopped(calls, pieces, &stop)
    DSPyRb.context(on_call: calls.method(:push)) { acting.call(question: "Weather?") { (pieces << _1).then(&stop) } }
  end

  it "returns at once on a break or a raise: the running call ends, reaching on_call with usage, and no turn starts" do
    calls = Queue.new
    pieces = []

    script(*turns(pause: 0.05))
    broke = stopped(calls, pieces) { break :broke }
    early = calls.size

    expect { stopped(calls, pieces) { raise "closed" } }.to raise_error(RuntimeError, "closed")

    late = Array.new(2) { calls.pop(timeout: Support::WAIT) }

    expect([broke, early, pieces.size, recorded.size]).to eq([:broke, 0, 2, 2])
    expect(late.map { [_1.outcome, _1.usage.nil?] }).to eq([["completed", false]] * 2)
  end
end

RSpec.describe DSPyRb, ".streamify, on a pool of one" do
  include Support::Streaming

  it "holds its pool slot until the call a stop left running ends, then frees it" do
    Support.fresh_python(lm: Support.openai, threads: 1) do
      script({ match: "quick", fields: { answer: "Quick." } }, { fields: { answer: "x" * 60 }, pause: 0.05 })
      calls = Queue.new
      began = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      stopping = -> { DSPyRb.context(on_call: calls.method(:push)) { answering.call(question: "?") { raise "x" } } }

      expect(&stopping).to raise_error(RuntimeError, "x")
      expect(DSPyRb::Predict["question -> answer"].call(question: "quick?").answer).to eq("Quick.")
      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - began).to be > calls.pop(timeout: 5).duration_ms / 1000.0
    end
  end

  it "lets its block make a call of its own, which runs once Python has ended the streamed call" do
    Support.fresh_python(lm: Support.openai, threads: 1) do
      script({ match: "quick", fields: { answer: "Quick." } }, { fields: { answer: Support::Streaming::ANSWER } })
      quick = []

      asking = quietly do
        answering.call(question: "?") do
          quick << DSPyRb::Predict["question -> answer"].call(question: "quick?").answer if quick.empty?
        end
      end

      expect([asking.value.answer, quick]).to eq([Support::Streaming::ANSWER, ["Quick."]])
    end
  end
end

RSpec.describe DSPyRb, ".streamify, ending other than by its answer", :one_python do
  include Support::Streaming

  it "gives the block nothing on a cache hit, and returns the Prediction" do
    script({ fields: { answer: Support::Streaming::ANSWER } })
    pieces = Array.new(2) { [] }

    hits = DSPyRb.context(lm: Support.openai(cache: true)) do
      pieces.map { |seen| answering.call(question: "Cached refund?") { seen << _1 }.spend.calls.first.cache_hit }
    end

    expect([pieces.map(&:empty?), hits, recorded.size]).to eq([[false, true], [false, true], 1])
  end

  it "fails after the pieces a provider sent when it fails mid-answer, its call recorded failed" do
    script({ fields: { answer: Support::Streaming::ANSWER }, cut: 5 })
    pieces = 0

    expect { answering.call(question: "?") { pieces += 1 } }
      .to raise_error(DSPyRb::LMServerError) { expect([_1.spend.calls.map(&:outcome), pieces]).to eq([["failed"], 2]) }
  end

  it "fails with Unavailable when its Python dies mid-stream, then streams on a new Python" do
    script({ fields: { answer: Support::Streaming::ANSWER }, pause: 0.05 })
    lost = DSPyRb::Runtime::Registry.current.pid
    killed = nil

    expect { answering.call(question: "?") { killed ||= Process.kill("KILL", lost) } }
      .to raise_error(DSPyRb::Unavailable)

    expect(answering.call(question: "Again?") { nil }.answer).to eq(Support::Streaming::ANSWER)
  end
end

RSpec.describe DSPyRb, ".streamify, called at once from many threads or fibers", :one_python do
  include Support::Streaming

  # Nine pool threads, past DSPy's 8 default workers, whose contended limiter never wakes a stream on another loop.
  it "streams on every call of one lambda from more threads than the pool, where DSPy's own listeners stream once" do
    Support.fresh_python(lm: Support.openai, threads: 9) do
      script({ fields: { answer: Support::Streaming::ANSWER }, pause: 0.01 })
      stream = answering

      own = Array.new(12) do |at|
        quietly { [].tap { |seen| stream.call(question: "#{at}?") { seen << Thread.current } } }
      end

      expect(own.map { _1.value.uniq == [_1] }).to eq([true] * 12)
    end
  end

  it "lets other fibers run while it streams under a fiber scheduler" do
    script({ fields: { answer: Support::Streaming::ANSWER }, pause: 0.02 })
    gaps = []
    pieces = []

    # Started first, as at an app's boot: setup's file reads under the scheduler warn that IO::Buffer is experimental.
    DSPyRb.start

    Async do |task|
      ticker = task.async { loop { gaps << Async::Clock.measure { sleep 0.01 } } }

      Array.new(2) { |at| task.async { answering.call(question: "Fiber #{at}?") { pieces << at } } }.each(&:wait)
      ticker.stop
    end

    expect([gaps.max, pieces.tally.keys.sort]).to match([be < 0.2, [0, 1]])
  end
end

RSpec.describe DSPyRb, ".streamify, refusing", :one_python do
  include Support::Streaming

  it "refuses a call in a tool, which its model is shown, and one with no block" do
    tool = Class.new(Support::Programs::Lookup) { tool_name "lookup" }
    stream = answering

    tool.define_method(:call) { |key:| stream.call(question: key) { nil } }

    script(*turns("can't stream"))

    acting(tool.new).call(question: "?") { nil }

    expect(recorded.last["body"]).to include("a call can't stream inside a tool or other code DSPy calls")
    expect { stream.call(question: "?") }.to raise_error(DSPyRb::Error, /takes a block/)
  end

  it "refuses no listeners or others, and a program that isn't a predictor" do
    [[["a"], /\[0\]/], [[], /the value given/]].each do |listeners, refusal|
      expect { DSPyRb.streamify(DSPyRb::Predict["q -> a"], stream_listeners: listeners) }
        .to raise_error(DSPyRb::Error, refusal)
    end

    expect { DSPyRb.streamify(Support::Programs::Answering.new, stream_listeners: [DSPyRb::StreamListener["a"]]) }
      .to raise_error(DSPyRb::Error, "streamify takes a Predict, ChainOfThought or ReAct, not a Support::Programs::Answering")
  end
end
