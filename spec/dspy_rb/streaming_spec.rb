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

RSpec.describe DSPyRb, ".streamify of a predictor with an LM of its own", :one_python do
  it "streams from its own LM, ahead of the one in force" do
    script({ fields: { answer: Support::Streaming::ANSWER } })

    seen = []
    listeners = [DSPyRb::StreamListener["answer"]]
    stream = DSPyRb.streamify(DSPyRb::Predict["question -> answer", lm: openai], stream_listeners: listeners)
    result = DSPyRb.context(lm: DSPyRb::DummyLM[[{ answer: "In force." }]]) { stream.call(question: "?") { seen << _1 } }

    expect([seen.map(&:chunk).join, result.spend.calls.map(&:model)])
      .to eq([Support::Streaming::ANSWER, ["openai/gpt-4.1-mini"]])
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

  it "refuses no listeners or others, a predict: the program doesn't hold, and a program of no kind DSPy has" do
    [[["a"], /\[0\]/], [[], /the value given/]].each do |listeners, refusal|
      expect { DSPyRb.streamify(DSPyRb::Predict["q -> a"], stream_listeners: listeners) }
        .to raise_error(DSPyRb::Error, refusal)
    end

    lone = DSPyRb::Predict["q -> answer"]
    stray = DSPyRb::StreamListener["answer", predict: lone]

    [Support::Programs::Querying.new, lone].each do |program|
      expect { DSPyRb.streamify(program, stream_listeners: [stray]) }
        .to raise_error(DSPyRb::Error, "DSPyRb::StreamListener's predict: is not the Module's")
    end

    expect { DSPyRb.streamify("q -> a", stream_listeners: [DSPyRb::StreamListener["a"]]) }
      .to raise_error(DSPyRb::Error, "streamify takes a Predict, ChainOfThought, ReAct or Module, not a String")
  end
end

RSpec.describe DSPyRb, ".streamify, a Module", :one_python do
  include Support::Streaming

  it "streams each predictor's field in turn on the caller's thread, and returns the Prediction with its whole spend" do
    script(*queries)
    seen = []
    prediction = querying.call(question: "Where?") { seen << [_1.predict_name, _1.chunk, Thread.current] }
    texts = seen.chunk_while { |one, two| one.first == two.first }.map { |run| [run[0][0], run.map { _1[1] }.join] }

    spent = [prediction, Support::Programs::Querying.new.call(question: "Where?")].map do |each|
      each.spend.calls.map { [_1.component, _1.usage, _1.cost] }
    end

    expect(texts).to eq([["query", Support::Streaming::QUERY], ["answer.predict", Support::Streaming::ANSWER]])
    expect([seen.map(&:last).uniq, prediction.answer, spent.uniq.map { _1.map(&:first) }])
      .to eq([[Thread.current], Support::Streaming::ANSWER, [%w[query answer.predict]]])
  end

  it "streams a ReAct it holds, its thoughts and DSPy's status at each of its Ruby tools" do
    script(*turns)
    seen = []
    program = Support::Programs::Acting.new(Support::Programs::Weather.new) { nil }

    result = DSPyRb.streamify(program, stream_listeners: [DSPyRb::StreamListener[:next_thought, allow_reuse: true]])
                   .call(question: "Weather?") { seen << (_1.is_a?(DSPyRb::StatusMessage) ? _1.message : _1.predict_name) }

    status = ["Calling tool lookup...", "Tool calling finished! Querying the LLM with tool calling results..."]

    expect([seen.uniq, result.answer]).to eq([["agent.react", *status, "Calling tool submit..."], "Sunny"])
  end
end

RSpec.describe DSPyRb, ".streamify, a Module run as its call runs it", :one_python do
  include Support::Streaming

  it "gives forward the caller's own, as Module#call does, never a copy through JSON" do
    script(*queries)

    program = Class.new(DSPyRb::Module) do
      define_method(:initialize) { super().tap { @query = DSPyRb::Predict["question -> query"] } }

      define_method(:forward) { |mode:, options:| @query.call(question: "#{mode.inspect} #{options.fetch(:depth)}") }
    end

    stream = DSPyRb.streamify(program.new, stream_listeners: [DSPyRb::StreamListener["query"]])

    expect(stream.call(mode: :fast, options: { depth: 2 }) { nil }.query).to eq(Support::Streaming::QUERY)
    expect(recorded.last["body"]).to include(":fast 2")
  end

  it "runs with no LM configured, where forward gives its predictors theirs" do
    script(*queries)
    lm = Support.openai

    program = Class.new(Support::Programs::Querying) do
      define_method(:forward) { |**inputs| DSPyRb.context(lm:) { super(**inputs) } }
    end

    stream = DSPyRb.streamify(program.new, stream_listeners: [DSPyRb::StreamListener["query"]])

    expect(Support.without_lm { stream.call(question: "?") { nil } }.answer).to eq(Support::Streaming::ANSWER)
  end
end

RSpec.describe DSPyRb, ".streamify, a Module's errors", :one_python do
  include Support::Streaming

  # The values a stream of `program` gives the block, its one listener on `field` made with `options`.
  def streamed(program, field = "answer", **options)
    stream = DSPyRb.streamify(program, stream_listeners: [DSPyRb::StreamListener[field, **options]])

    [].tap { |seen| stream.call(question: "?") { seen << _1 } }
  end

  it "takes a field two predictors share from predict:, named by predict_name:, else raises DSPy's own error" do
    script({ match: "A short plan", fields: { answer: "Inner." } }, { fields: { answer: Support::Streaming::ANSWER } })
    program = Support::Programs::Nested.new
    inner = program.named_predictors.to_h.fetch("inner.answer.predict")
    named = [{ predict: inner, predict_name: "inner" }, { predict: inner }].map { streamed(program, **_1) }

    expect(named.map { |seen| [seen.map(&:predict_name).uniq, seen.map(&:chunk).join] })
      .to eq([[["inner"], "Inner."], [[nil], "Inner."]])

    expect { streamed(program, predict_name: "inner") }
      .to raise_error(DSPyRb::DSPyError, /ValueError: Signature field answer is not unique/)

    expect { streamed(program, "missing") }.to raise_error(DSPyRb::DSPyError, /TypeError: cannot unpack/)
  end

  it "refuses a marked input as its predictor takes it, nothing sent, raised as Module#call raises it" do
    script(*queries)
    marked = "<<CUSTOM-TYPE-START-IDENTIFIER>>"
    refusal = DSPyRb::Values::Markers.marked("DSPyRb::Predict#call's input")

    expect { querying.call(question: marked) { nil } }.to raise_error(DSPyRb::Error, refusal)
    expect(recorded.size).to eq(0)
  end
end

RSpec.describe DSPyRb, ".streamify, a Module whose forward raises", :one_python do
  include Support::Streaming

  it "raises a predictor's error with the whole spend, and any other raise as Module#call raises it" do
    script({ match: "fields `query`", fields: { query: "q" } }, { match: "fields `answer`", status: 500 })

    expect { querying.call(question: "?") { nil } }
      .to raise_error(DSPyRb::LMServerError) { expect(_1.spend.calls.map(&:outcome)).to eq(%w[completed failed]) }

    unkeyed = DSPyRb::LM["openai/gpt-4.1-mini", api_key_env: "UNSET_IN_THE_SPECS"]

    program = Class.new(Support::Programs::Querying) do
      define_method(:forward) { |**inputs| DSPyRb.context(lm: unkeyed) { super(**inputs) } }
    end

    stream = DSPyRb.streamify(program.new, stream_listeners: [DSPyRb::StreamListener["query"]])

    raised = [-> { program.new.call(question: "?") }, -> { stream.call(question: "?") { nil } }].map do |run|
      run.call
    rescue DSPyRb::Refused => e
      [e.message, e.cause]
    end

    expect(raised).to eq([["UNSET_IN_THE_SPECS, which api_key_env names, is not set", nil]] * 2)
  end
end

RSpec.describe DSPyRb, ".streamify, a Module stopped or cached", :one_python do
  include Support::Streaming

  it "returns at once on a raise in the block: the running call ends, reaching on_call, and the next never starts" do
    script(*queries(pause: 0.05))
    calls = Queue.new

    expect { DSPyRb.context(on_call: calls.method(:push)) { querying.call(question: "?") { raise "closed" } } }
      .to raise_error(RuntimeError, "closed")

    early = calls.size
    late = calls.pop(timeout: Support::WAIT)

    expect([early, late.component, late.outcome, late.usage.nil?, calls.pop(timeout: 0.5), recorded.size])
      .to eq([0, "query", "completed", false, nil, 1])
  end

  it "gives the block nothing on a cache hit, each call of the program a hit" do
    script(*queries)
    pieces = Array.new(2) { [] }

    hits = DSPyRb.context(lm: Support.openai(cache: true)) do
      pieces.map { |seen| querying.call(question: "Cached query?") { seen << _1 }.spend.calls.map(&:cache_hit) }
    end

    expect([pieces.map(&:empty?), hits, recorded.size]).to eq([[false, true], [[false, false], [true, true]], 2])
  end
end

RSpec.describe DSPyRb, ".streamify, a Module from more threads than the pool" do
  include Support::Streaming

  it "streams each call's pieces to its own thread" do
    Support.fresh_python(lm: Support.openai, threads: 2) do
      script(*queries(pause: 0.01))
      stream = querying

      own = Array.new(6) do |at|
        quietly { [].tap { |seen| seen << stream.call(question: "#{at}?") { seen << Thread.current }.answer } }
      end

      expect(own.map { _1.value.uniq == [_1, Support::Streaming::ANSWER] }).to eq([true] * 6)
    end
  end
end
