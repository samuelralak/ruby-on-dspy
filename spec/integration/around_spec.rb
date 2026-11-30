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

RSpec.describe "An around hook that rescues every error", :python do
  include_context "with an around hook that sets a tenant"

  it "still has a call its gate refuses go unsent: the caller gets the refusal, and the listeners one unsent report" do
    rescuing = lambda do |&run|
      run.call
    rescue StandardError
      nil
    end

    refusing = ->(_) { raise IOError, "over budget" }
    listener = ->(call) { seen << call.outcome }

    raised = begin
      DSPyRb.context(around: rescuing, before_call: refusing, on_call: listener) { predict.call(question: "?") }

      nil
    rescue IOError => e
      e.message
    end

    sleep 0.3

    expect([raised, recorded.size, noted]).to eq(["over budget", 0, ["unsent"]])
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
