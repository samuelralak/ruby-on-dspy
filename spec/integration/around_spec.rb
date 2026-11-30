# frozen_string_literal: true

RSpec.shared_context "with an around hook that sets a tenant" do
  include Support::Programs

  let(:seen) { Queue.new }

  let(:predict) { DSPyRb::Predict["question -> answer"] }

  before { script({ fields: { answer: "Paris" } }) }

  # As a tenant gem's block form: the tenant set on the running thread, then put back.
  def tenant(name)
    lambda do |&run|
      saved = Thread.current[:tenant]

      Thread.current[:tenant] = name
      run.call
    ensure
      Thread.current[:tenant] = saved
    end
  end

  # Records the tenant on the thread it runs on, under `name`.
  def noting(name)
    ->(*) { seen << [name, Thread.current[:tenant]] }
  end

  def noted
    Array.new(seen.size) { seen.pop }
  end
end

RSpec.describe "An around hook under an evaluate", :python do
  include_context "with an around hook that sets a tenant"

  let(:devset) { %w[q1 q2].map { DSPyRb::Example[question: _1, answer: "Paris"].with_inputs(:question) } }

  it "runs around a Module's forward and a metric, each called back on a thread of the gem's own" do
    forwarding = program do
      def forward(question:)
        @log << Thread.current[:tenant]
        @answer.call(question:)
      end
    end

    DSPyRb.context(around: tenant("acme")) do
      DSPyRb::Evaluate[devset:, metric: noting(:metric), num_threads: 1].call(forwarding)
    end

    expect([forwarding.log, noted]).to eq([%w[acme acme], [[:metric, "acme"], [:metric, "acme"]]])
  end
end

RSpec.describe "Around hooks stacked over a ReAct", :python do
  include_context "with an around hook that sets a tenant"

  # The weather in Paris, noting the tenant on the thread the tool runs on.
  def weather
    log = seen

    Class.new(Support::Programs::Weather) do
      tool_name "lookup"

      define_method(:call) do |key:|
        log << [:tool, Thread.current[:tenant]]
        "Sunny in #{key}"
      end
    end.new
  end

  it "run around its tool and a gate, the innermost closest, and around no code on the caller's own thread" do
    calling = ->(name, args) { { next_thought: "Next.", tool_calls: { tool_calls: [{ name:, args: }] } } }

    script({ match: "Sunny in", fields: calling["submit", { answer: "Sunny" }] }, { fields: calling["lookup", {}] })

    agent = DSPyRb::ReAct["question -> answer", tools: [weather], max_iters: 2]

    DSPyRb.context(around: tenant("app"), on_call: noting(:listener)) do
      DSPyRb.context(around: tenant("driver"), before_call: noting(:gate)) { agent.call(question: "?") }
    end

    expect(noted.uniq).to eq([[:gate, "driver"], [:listener, nil], [:tool, "driver"]])
  end
end

RSpec.describe "An around hook that never runs its block", :python do
  include_context "with an around hook that sets a tenant"

  it "fails the code it wraps with the gem's error, so a gate it skips refuses the call" do
    raised = begin
      DSPyRb.context(around: ->(&_run) {}, before_call: noting(:gate)) { predict.call(question: "?") }
    rescue DSPyRb::Error => e
      e.message
    end

    expect([raised, noted, recorded.size]).to eq(["an around hook did not run its block", [], 0])
  end
end

RSpec.describe "An around hook that runs its block twice", :python do
  include_context "with an around hook that sets a tenant"

  it "fails the code it wraps at the second run, so its gate is asked once and the call is refused" do
    twice = lambda do |&run|
      run.call
      run.call
    end

    raised = begin
      DSPyRb.context(around: twice, before_call: noting(:gate)) { predict.call(question: "?") }

      nil
    rescue DSPyRb::Error => e
      e.message
    end

    expect([raised, noted.size, recorded.size]).to eq(["an around hook ran its block twice", 1, 0])
  end
end

RSpec.describe "An around hook that rescues a gate's refusal", :python do
  include_context "with an around hook that sets a tenant"

  # Rescues what these gates raise, a StandardError or not, as a hook rescuing every error would.
  let(:rescuing) do
    lambda do |&run|
      run.call
    rescue StandardError, ScriptError
      nil
    end
  end

  [IOError, NotImplementedError].each do |error|
    it "cannot hide a gate's #{error}: the call raises it, nothing is sent, and the listeners take one unsent report" do
      refusing = ->(_) { raise error, "over budget" }
      listener = ->(call) { seen << call.outcome }

      raised = begin
        DSPyRb.context(around: rescuing, before_call: refusing, on_call: listener) { predict.call(question: "?") }

        nil
      rescue error => e
        e.message
      end

      sleep 0.3

      expect([raised, recorded.size, noted]).to eq(["over budget", 0, ["unsent"]])
    end
  end
end

RSpec.describe "An around hook that rescues a listener's raise", :python do
  include_context "with an around hook that sets a tenant"

  it "cannot hide it: the evaluate still stops at the call, raising the listener's error" do
    rescuing = lambda do |&run|
      run.call
    rescue StandardError
      nil
    end

    devset = %w[q1 q2].map { DSPyRb::Example[question: _1, answer: "Paris"].with_inputs(:question) }
    evaluate = DSPyRb::Evaluate[devset:, metric: ->(_example, _prediction) { true }, num_threads: 1]
    tracer = ->(_) { raise ArgumentError, "tracer down" }

    raised = begin
      DSPyRb.context(around: rescuing, on_call: tracer) { evaluate.call(Support::Programs::Answering.new) }

      nil
    rescue ArgumentError => e
      e.message
    end

    sleep 0.3

    expect([raised, recorded.size]).to eq(["tracer down", 1])
  end
end

RSpec.shared_context "with a ReAct whose tool an around hook wraps" do
  include_context "with an around hook that sets a tenant"

  # A lookup tool whose call is `body`.
  def lookup(body)
    Class.new(Support::Programs::Weather) do
      tool_name "lookup"

      define_method(:call) { |key:| body.call(key) }
    end.new
  end

  # The tool's result DSPy gave the model, with `hook` around the tool.
  def result_of(tool, hook)
    calling = ->(name, args) { { next_thought: "Next.", tool_calls: { tool_calls: [{ name:, args: }] } } }

    script({ match: "fallback", fields: calling["submit", { answer: "Sunny" }] }, { fields: calling["lookup", {}] })

    agent = DSPyRb::ReAct["question -> answer", tools: [tool], max_iters: 2]

    result = DSPyRb.context(around: hook) { agent.call(question: "?") }

    result.history["messages"].first.dig("tool_calls", "tool_call_results", "tool_call_results", 0, "value")
  end
end

RSpec.describe "An around hook that rescues a tool's error", :python do
  include_context "with a ReAct whose tool an around hook wraps"

  it "gives DSPy the hook's fallback, as plain Ruby would" do
    rescuing = lambda do |&run|
      run.call
    rescue IOError
      "fallback"
    end

    expect(result_of(lookup(->(_) { raise IOError, "down" }), rescuing)).to eq("fallback")
  end
end

RSpec.describe "An around hook that bounds a tool with Timeout", :python do
  include_context "with a ReAct whose tool an around hook wraps"

  it "gives DSPy its fallback where it rescues Timeout::Error, and no error of Timeout's own" do
    bounded = lambda do |&run|
      Timeout.timeout(0.1) { run.call }
    rescue Timeout::Error
      "fallback"
    end

    expect(result_of(lookup(->(_) { sleep 2 }), bounded)).to eq("fallback")
  end
end

RSpec.describe "An around hook beside a listener taking a late call", :python do
  include_context "with an around hook that sets a tenant"

  it "runs around it, though the call arrives on a thread of the gem's own after its program moved on" do
    rules = [{ match: "slow", fields: { answer: "late" }, delay: 0.6 }, { fields: { answer: "Paris" } }]

    # Python started, so the Timeout below finds the slow call sent.
    predict.call(question: "warm")
    script(*rules)

    timing = program do
      def forward(question:)
        Timeout.timeout(0.2) { @answer.call(question:) }
      rescue Timeout::Error
        DSPyRb::Prediction[answer: "timed out"]
      end
    end

    DSPyRb.context(around: tenant("acme"), on_call: noting(:late)) { timing.call(question: "slow") }

    expect { wait_until(3) { seen.size == 1 } }.not_to raise_error
    expect(noted).to eq([[:late, "acme"]])
  end
end

RSpec.describe "An around hook beside a listener taking a call its gate refused", :python do
  include_context "with an around hook that sets a tenant"

  it "runs around it on the callback's thread, where it sees the caller's fiber storage too" do
    refusing = ->(_) { raise IOError, "over budget" }
    listener = ->(_) { seen << [Thread.current[:tenant], Fiber[:app_user]] }

    Fiber.new(storage: { app_user: "u1" }) do
      DSPyRb.context(around: tenant("acme"), on_call: listener, before_call: refusing) { predict.call(question: "?") }
    rescue IOError
      nil
    end.resume

    expect(noted).to eq([%w[acme u1]])
  end
end
