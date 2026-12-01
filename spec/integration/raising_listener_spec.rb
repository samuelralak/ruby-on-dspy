# frozen_string_literal: true

RSpec.shared_context "with a listener that raises" do
  include Support::Programs

  let(:seen) { [] }

  let(:rows) { 6 }

  let(:devset) { Array.new(rows) { DSPyRb::Example[question: "q#{_1}", answer: "Paris"].with_inputs(:question) } }

  let(:anything) { ->(_example, _prediction) { true } }

  # Takes each call, then raises at each whose count, from 1, `raises` picks.
  def listener(raises = ->(_) { true })
    lock = Mutex.new

    ->(call) { raise "over budget" if raises.call(lock.synchronize { seen.push(call).size }) }
  end

  def evaluated(program, on_call: listener, threads: 2, metric: anything)
    DSPyRb.context(on_call:) { DSPyRb::Evaluate[devset:, metric:, num_threads: threads].call(program) }
  end

  # What the block raised, and the provider's requests a moment on, so any sent after the raise count too.
  def stopped
    raised = begin
      yield
      nil
    rescue StandardError => e
      "#{e.class}: #{e.message}"
    end

    sleep 0.5

    [raised, recorded.size]
  end
end

RSpec.shared_context "with a raising listener over one that records" do
  include_context "with a listener that raises"

  let(:taken) { [] }

  # `outer` stacked over `inner`, which by default records each call it takes in `taken`.
  def stacked(outer, inner = ->(call) { taken << call }, &block)
    DSPyRb.context(on_call: outer) { DSPyRb.context(on_call: inner, &block) }
  end

  # An inner listener that takes each call a second late, as a tracer exporting over the network may.
  let(:lagging) do
    lambda do |call|
      sleep 1
      taken << call
    end
  end
end

RSpec.describe "An on_call listener that raises within a Module's forward", :python do
  include_context "with a listener that raises"

  before { script({ fields: { answer: "Paris" } }) }

  it "stops an evaluate of it, which raises the listener's error, with no request after those in flight" do
    answering = program do
      def forward(question:)
        @answer.call(question:)
      end
    end

    expect(stopped { evaluated(answering) }).to match(["RuntimeError: over budget", a_value <= 2])
  end

  it "stops an evaluate though the forward rescues every error" do
    rescuing = program do
      def forward(question:)
        @answer.call(question:)
      rescue StandardError
        DSPyRb::Prediction[answer: "Paris"]
      end
    end

    expect(stopped { evaluated(rescuing) }).to match(["RuntimeError: over budget", a_value <= 2])
  end
end

RSpec.describe "An on_call listener that raises within a compile's teacher", :python do
  include_context "with a listener that raises"

  before { script({ fields: { answer: "Paris" } }) }

  it "stops the whole compile at once, every round of every row, and the compile raises the listener's error" do
    answering = program do
      def forward(question:)
        @answer.call(question:)
      end
    end

    optimizer = DSPyRb::BootstrapFewShot[metric: ->(_example, _prediction, _trace) { false }, max_rounds: 2]

    expect(stopped { DSPyRb.context(on_call: listener) { optimizer.compile(answering, trainset: devset) } })
      .to eq(["RuntimeError: over budget", 1])
  end
end

RSpec.describe "An on_call listener that raises within a metric", :python do
  include_context "with a listener that raises"

  it "stops an evaluate at the metric's judge, the call after the program's first" do
    script({ match: "`verdict`", fields: { verdict: "yes" } }, { fields: { answer: "Paris" } })

    judge = DSPyRb::Predict["answer -> verdict"]
    metric = ->(_example, prediction) { judge.call(answer: prediction.answer).verdict == "yes" }
    second = listener(->(count) { count == 2 })

    expect(stopped { evaluated(DSPyRb::Predict["question -> answer"], on_call: second, threads: 1, metric:) })
      .to eq(["RuntimeError: over budget", 2])
  end
end

RSpec.describe "An on_call listener that raises within a ReAct's tool", :python do
  include_context "with a listener that raises"

  it "stops the ReAct at the tool's own predictor, though the tool's errors are shown to the model" do
    turn = { next_thought: "Next.", tool_calls: { tool_calls: [{ name: "lookup", args: {} }] } }

    script({ match: "`found`", fields: { found: "x" } }, { fields: turn })

    agent = DSPyRb::ReAct["question -> answer", tools: [Support::Programs::Failing.new], max_iters: 3]
    second = listener(->(count) { count == 2 })

    expect(stopped { DSPyRb.context(on_call: second) { agent.call(question: "?") } })
      .to eq(["RuntimeError: over budget", 2])
  end
end

RSpec.describe "An on_call listener in force around a call a Timeout cancels", :python do
  include_context "with a listener that raises"

  let(:devset) { %w[slow fast].map { DSPyRb::Example[question: _1, answer: "Paris"].with_inputs(:question) } }

  it "leaves the Timeout to cancel that call alone, so the evaluate goes on" do
    script({ match: "slow", fields: { answer: "late" }, delay: 1.0 }, { fields: { answer: "Paris" } })

    timing = program do
      def forward(question:)
        Timeout.timeout(0.3) { @answer.call(question:) }
      rescue Timeout::Error
        DSPyRb::Prediction[answer: "timed out"]
      end
    end

    result = evaluated(timing, on_call: ->(call) { seen << call }, threads: 1)

    expect(result.results.map { _2.answer }).to eq(["timed out", "Paris"])
    expect(recorded.size).to eq(2)
  end
end

RSpec.describe "An on_call listener that raises at a call a Timeout left running", :python do
  include_context "with a listener that raises"

  let(:devset) { %w[slow f1 f2 f3 f4 f5].map { DSPyRb::Example[question: _1, answer: "Paris"].with_inputs(:question) } }

  it "still stops the evaluate, which runs on, though the call's own request had stopped" do
    script({ match: "slow", fields: { answer: "late" }, delay: 1.0 }, { fields: { answer: "Paris" }, delay: 0.2 })

    timing = program do
      def forward(question:)
        Timeout.timeout(0.3) { @answer.call(question:) }
      rescue Timeout::Error
        DSPyRb::Prediction[answer: "timed out"]
      end
    end

    late = ->(call) { raise "over budget" if call.messages.to_s.include?("slow") }

    expect(stopped { evaluated(timing, on_call: late, threads: 1) })
      .to match(["RuntimeError: over budget", a_value <= 2])
  end
end

RSpec.describe "An on_call listener that raises at a call a Timeout left running in a Module called directly",
               :python do
  include_context "with a listener that raises"

  let(:rules) { [{ match: "slow", fields: { answer: "late" }, delay: 0.6 }, { fields: { answer: "Paris" } }] }

  it "refuses the forward's next call, made once the late call came, and raises its error" do
    script(*rules)

    # Python started, so the Timeout below finds the slow call sent.
    DSPyRb::Predict["question -> answer"].call(question: "warm")
    script(*rules)

    timing = program do
      def forward(question:)
        Timeout.timeout(0.2) { @answer.call(question:) }
      rescue Timeout::Error
        sleep 0.8

        @answer.call(question: "fast")
      end
    end

    late = ->(call) { raise "over budget" if call.messages.to_s.include?("slow") }

    expect(stopped { DSPyRb.context(on_call: late) { timing.call(question: "slow") } })
      .to eq(["RuntimeError: over budget", 1])
  end
end

RSpec.describe "An on_call listener that raises with calls in flight", :python do
  include_context "with a listener that raises"

  let(:rows) { 4 }

  it "still gets each call sent before its raise, though it raises at each" do
    script({ fields: { answer: "Paris" }, delay: 0.5 })

    raised, = stopped { evaluated(DSPyRb::Predict["question -> answer"], threads: 4) }

    expect(raised).to eq("RuntimeError: over budget")
    expect { wait_until(5) { seen.size == 4 } }.not_to raise_error
    expect(recorded.size).to eq(4)
  end
end

RSpec.describe "An on_call listener that raises in a Module called directly", :python do
  include_context "with a listener that raises"

  it "refuses the forward's later calls and raises its error, though the forward rescues every error" do
    script({ fields: { answer: "Paris" } })

    rescuing = program do
      def forward(question:)
        answers = Array.new(3) do
          @answer.call(question:).answer
        rescue StandardError => e
          e.message
        end

        DSPyRb::Prediction[answer: answers.join(",")]
      end
    end

    expect(stopped { DSPyRb.context(on_call: listener) { rescuing.call(question: "?") } })
      .to eq(["RuntimeError: over budget", 1])
  end
end

RSpec.describe "An on_call listener that raises in a Module whose forward wraps errors", :python do
  include_context "with a listener that raises"

  it "refuses the forward's later call and raises its error, though the forward raises its own in its place" do
    script({ fields: { answer: "Paris" } })

    wrapping = program do
      def forward(question:)
        begin
          @answer.call(question:)
        rescue StandardError
          nil
        end

        @answer.call(question:)
      rescue StandardError => e
        log << e.class
        raise ArgumentError, "wrapped #{e.message}"
      end
    end

    expect(stopped { DSPyRb.context(on_call: listener) { wrapping.call(question: "?") } })
      .to eq(["RuntimeError: over budget", 1])
    expect(wrapping.log).to eq([RuntimeError])
  end
end

RSpec.describe "An on_call listener that raises in a Module within a Module called directly", :python do
  include_context "with a listener that raises"

  it "refuses the outer forward's next call and raises its error, though the outer forward rescues it" do
    script({ fields: { answer: "Paris" } })

    outer = program do
      def initialize
        super
        @inner = Support::Programs::Answering.new
      end

      def forward(question:)
        first = begin
          @inner.call(question:).answer
        rescue StandardError => e
          e.message
        end

        DSPyRb::Prediction[answer: "#{first},#{@answer.call(question:).answer}"]
      end
    end

    first = listener(->(count) { count == 1 })

    expect(stopped { DSPyRb.context(on_call: first) { outer.call(question: "?") } })
      .to eq(["RuntimeError: over budget", 1])
  end
end

RSpec.describe "An on_call listener that raises in an evaluate's metric within a Module called directly", :python do
  include_context "with a listener that raises"

  it "refuses the forward's later calls and raises its error, though the forward rescues the evaluate's" do
    script({ match: "`verdict`", fields: { verdict: "yes" } }, { fields: { answer: "Paris" } })

    judging = program do
      def forward(question:)
        judge = DSPyRb::Predict["answer -> verdict"]
        metric = ->(_example, prediction) { judge.call(answer: prediction.answer).verdict == "yes" }
        rows = [DSPyRb::Example[question:, answer: "Paris"].with_inputs(:question)]

        begin
          DSPyRb::Evaluate[devset: rows, metric:, num_threads: 1].call(@answer)
        rescue StandardError
          nil
        end

        @answer.call(question:)
      end
    end

    second = listener(->(count) { count == 2 })

    expect(stopped { DSPyRb.context(on_call: second) { judging.call(question: "?") } })
      .to eq(["RuntimeError: over budget", 2])
  end
end

RSpec.describe "An on_call listener that raises two requests deep", :python do
  include_context "with a listener that raises"

  it "stops an evaluate at a ReAct tool's predictor inside a forward" do
    turn = { next_thought: "Next.", tool_calls: { tool_calls: [{ name: "lookup", args: {} }] } }

    script({ match: "`found`", fields: { found: "x" } }, { fields: turn })

    agentic = program do
      def initialize
        super
        @agent = DSPyRb::ReAct["question -> answer", tools: [Support::Programs::Failing.new], max_iters: 1]
      end

      def forward(question:)
        @agent.call(question:)
      end
    end

    second = listener(->(count) { count == 2 })

    expect(stopped { evaluated(agentic, on_call: second, threads: 1) }).to eq(["RuntimeError: over budget", 2])
  end
end

RSpec.describe "An on_call listener that raises over one that records", :python do
  include_context "with a raising listener over one that records"

  before { script({ fields: { answer: "Paris" } }) }

  it "leaves the inner one a call made on the caller's thread, and raises the outer's error" do
    expect(stopped { stacked(listener) { DSPyRb::Predict["question -> answer"].call(question: "?") } })
      .to eq(["RuntimeError: over budget", 1])
    expect(taken.size).to eq(1)
  end

  it "leaves the inner one a call of a request made within a callback, and raises the outer's error" do
    evaluate = DSPyRb::Evaluate[devset:, metric: anything, num_threads: 1]

    expect(stopped { stacked(listener) { evaluate.call(Support::Programs::Answering.new) } })
      .to eq(["RuntimeError: over budget", 1])
    expect(taken.size).to eq(1)
  end
end

RSpec.describe "An on_call listener that raises at a late call, over one that records", :python do
  include_context "with a raising listener over one that records"

  let(:rules) { [{ match: "slow", fields: { answer: "late" }, delay: 0.6 }, { fields: { answer: "Paris" } }] }

  it "leaves the inner one the call a Timeout left running, and the program raises the outer's error" do
    script(*rules)

    # Python started, so the Timeout below finds the slow call sent.
    DSPyRb::Predict["question -> answer"].call(question: "warm")
    script(*rules)

    timing = program do
      def forward(question:)
        Timeout.timeout(0.2) { @answer.call(question:) }
      rescue Timeout::Error
        sleep 0.8

        @answer.call(question: "fast")
      end
    end

    late = ->(call) { raise "over budget" if call.messages.to_s.include?("slow") }

    expect(stopped { stacked(late) { timing.call(question: "slow") } }).to eq(["RuntimeError: over budget", 1])
    expect(taken.map { _1.messages.to_s.include?("slow") }).to eq([true])
  end
end

RSpec.describe "Two on_call listeners that raise at one call", :python do
  include_context "with a raising listener over one that records"

  it "each take the call, which raises the outer's error" do
    script({ fields: { answer: "Paris" } })

    inner = lambda do |call|
      taken << call
      raise IOError, "tracer down"
    end

    expect(stopped { stacked(listener, inner) { DSPyRb::Predict["question -> answer"].call(question: "?") } })
      .to eq(["RuntimeError: over budget", 1])
    expect([seen.size, taken.size]).to eq([1, 1])
  end
end

RSpec.describe "An on_call listener a Timeout interrupts", :python do
  include_context "with a raising listener over one that records"

  it "stops the call at once, and no listener inside it takes the call" do
    script({ fields: { answer: "Paris" } })

    predict = DSPyRb::Predict["question -> answer"]
    entered = Queue.new

    slow = lambda do |_call|
      entered << true
      sleep 2
    end

    # Python started, so the Timeout lands in the listener.
    predict.call(question: "warm")

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    expect { Timeout.timeout(0.5) { stacked(slow) { predict.call(question: "?") } } }.to raise_error(Timeout::Error)
    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 1.5
    expect(entered.size).to eq(1)

    sleep 0.5

    expect(taken).to be_empty
  end
end

RSpec.describe "An on_call listener that raises over a slow one, in a Module called directly", :python do
  include_context "with a raising listener over one that records"

  it "stops it at the raise, though a Timeout the forward rescues lands in the slow one" do
    script({ fields: { answer: "Paris" } })

    # Python started, so each Timeout below lands in the slow listener.
    DSPyRb::Predict["question -> answer"].call(question: "warm")
    script({ fields: { answer: "Paris" } })

    retrying = program do
      def forward(question:)
        3.times do
          return Timeout.timeout(0.3) { @answer.call(question:) }
        rescue Timeout::Error
          @log << :timed_out
        end

        DSPyRb::Prediction[answer: "gave up"]
      end
    end

    expect(stopped { stacked(listener, lagging) { retrying.call(question: "?") } })
      .to eq(["RuntimeError: over budget", 1])
  end
end

RSpec.describe "An on_call listener that raises over a slow one, in an evaluate", :python do
  include_context "with a raising listener over one that records"

  it "stops an evaluate of a Module at the raise, though a Timeout in its forward lands in the slow one" do
    script({ fields: { answer: "Paris" } })

    # Python started, so each Timeout below lands in the slow listener.
    DSPyRb::Predict["question -> answer"].call(question: "warm")
    script({ fields: { answer: "Paris" } })

    timing = program do
      def forward(question:)
        Timeout.timeout(0.3) { @answer.call(question:) }
      end
    end

    evaluate = DSPyRb::Evaluate[devset:, metric: anything, num_threads: 1]

    expect(stopped { stacked(listener, lagging) { evaluate.call(timing) } })
      .to match(["RuntimeError: over budget", a_value <= 2])
  end
end

RSpec.describe "An on_call listener that raises at the first call, over one slow to take it", :python do
  include_context "with a raising listener over one that records"

  let(:rows) { 24 }

  let(:evaluate) { DSPyRb::Evaluate[devset:, metric: anything, num_threads: 4] }

  # Slow only at the call the outer one raised at.
  let(:inner) do
    lambda do |call|
      sleep 1 if call.equal?(seen.first)
      taken << call
    end
  end

  before { script({ fields: { answer: "Paris" }, delay: 0.1 }) }

  it "stops an evaluate of a Predict on four threads at the raise, while the slow one takes it" do
    predict = DSPyRb::Predict["question -> answer"]

    expect(stopped { stacked(listener(->(count) { count == 1 }), inner) { evaluate.call(predict) } })
      .to match(["RuntimeError: over budget", a_value <= 8])
  end

  it "stops an evaluate of a Module on four threads at the raise, while the slow one takes it" do
    answering = Support::Programs::Answering.new

    expect(stopped { stacked(listener(->(count) { count == 1 }), inner) { evaluate.call(answering) } })
      .to match(["RuntimeError: over budget", a_value <= 8])
  end
end

RSpec.describe "An on_call listener that raises at a late call, over one slow to take it", :python do
  include_context "with a raising listener over one that records"

  let(:rules) { [{ match: "slow", fields: { answer: "late" }, delay: 0.6 }, { fields: { answer: "Paris" } }] }

  def slow?(call)
    call.messages.to_s.include?("slow")
  end

  it "refuses the forward's next call, made while the slow one still takes the late call" do
    script(*rules)

    # Python started, so the Timeout below finds the slow call sent.
    DSPyRb::Predict["question -> answer"].call(question: "warm")
    script(*rules)

    timing = program do
      def forward(question:)
        Timeout.timeout(0.2) { @answer.call(question:) }
      rescue Timeout::Error
        sleep 0.8

        @answer.call(question: "fast")
      end
    end

    outer = ->(call) { raise "over budget" if slow?(call) }

    inner = lambda do |call|
      sleep 1 if slow?(call)
      taken << call
    end

    expect(stopped { stacked(outer, inner) { timing.call(question: "slow") } }).to eq(["RuntimeError: over budget", 1])
  end
end
