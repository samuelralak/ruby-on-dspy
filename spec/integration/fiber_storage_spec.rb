# frozen_string_literal: true

RSpec.shared_context "with a key in the caller's fiber storage" do
  include Support::Programs

  let(:read) { [] }

  let(:devset) { %w[q1 q2].map { DSPyRb::Example[question: _1, answer: "Paris"].with_inputs(:question) } }

  let(:anything) { ->(_example, _prediction) { true } }

  # The block run as an app runs it, its fiber holding a key of the app's own.
  def as_user(user, &)
    Fiber.new(storage: { app_user: user }, &).resume
  end
end

RSpec.describe "The caller's fiber storage in a Module's forward", :python do
  include_context "with a key in the caller's fiber storage"

  it "reaches it under an evaluate, and its writes reach neither the caller nor the next callback" do
    script({ fields: { answer: "Paris" } })

    reading = program do
      def forward(question:)
        @log << Fiber[:app_user]
        Fiber[:app_user] = "changed"

        @answer.call(question:)
      end
    end

    after = as_user("u1") do
      DSPyRb::Evaluate[devset:, metric: anything, num_threads: 1].call(reading)
      Fiber[:app_user]
    end

    expect([reading.log, after]).to eq([%w[u1 u1], "u1"])
  end
end

RSpec.describe "The caller's fiber storage in a metric", :python do
  include_context "with a key in the caller's fiber storage"

  it "reaches it under an evaluate" do
    script({ fields: { answer: "Paris" } })

    metric = lambda do |_example, _prediction|
      read << Fiber[:app_user]
      true
    end

    as_user("u1") { DSPyRb::Evaluate[devset:, metric:, num_threads: 1].call(DSPyRb::Predict["question -> answer"]) }

    expect(read).to eq(%w[u1 u1])
  end
end

RSpec.describe "The caller's fiber storage, when it has stored nothing", :python do
  include_context "with a key in the caller's fiber storage"

  # Ruby 3.3 and later give such a fiber nil storage, not an empty hash.
  it "still lets a metric run under an evaluate" do
    script({ fields: { answer: "Paris" } })

    metric = lambda do |_example, _prediction|
      read << :ran
      true
    end

    evaluate = DSPyRb::Evaluate[devset:, metric:, num_threads: 1]

    Fiber.new(storage: nil) { evaluate.call(DSPyRb::Predict["question -> answer"]) }.resume

    expect(read).to eq(%i[ran ran])
  end
end

RSpec.describe "The caller's fiber storage in a ReAct's tool", :python do
  include_context "with a key in the caller's fiber storage"

  def turn(match, name, **args)
    { match:, fields: { next_thought: "Next.", tool_calls: { tool_calls: [{ name:, args: }] } } }
  end

  it "reaches it" do
    script(turn("Sunny", "submit", answer: "Sunny"), turn("", "lookup"))

    log = read

    weather = Class.new(Support::Programs::Weather) do
      tool_name "lookup"

      define_method(:call) do |key:|
        log << Fiber[:app_user]
        super(key:)
      end
    end

    as_user("u1") { DSPyRb::ReAct["question -> answer", tools: [weather.new]].call(question: "Weather?") }

    expect(read).to eq(["u1"])
  end
end

RSpec.describe "The caller's fiber storage in a listener of a request made within a callback", :python do
  include_context "with a key in the caller's fiber storage"

  it "reaches it under an evaluate of a Module" do
    script({ fields: { answer: "Paris" } })

    as_user("u1") do
      DSPyRb.context(on_call: ->(_call) { read << Fiber[:app_user] }) do
        DSPyRb::Evaluate[devset:, metric: anything, num_threads: 1].call(Support::Programs::Answering.new)
      end
    end

    expect(read).to eq(%w[u1 u1])
  end
end

RSpec.describe "The caller's fiber storage in the listener of a call a Timeout left running", :python do
  include_context "with a key in the caller's fiber storage"

  it "reaches it, each caller's its own" do
    script({ match: "slow", fields: { answer: "late" }, delay: 0.6 }, { fields: { answer: "Paris" } })

    predict = DSPyRb::Predict["question -> answer"]

    # Python started, so each Timeout below finds its slow call sent.
    predict.call(question: "warm")

    %w[u1 u2].each do |user|
      as_user(user) do
        DSPyRb.context(on_call: ->(_call) { read << Fiber[:app_user] }) do
          Timeout.timeout(0.2) { predict.call(question: "slow") }
        rescue Timeout::Error
          nil
        end
      end
    end

    expect { wait_until(5) { read.size == 2 } }.not_to raise_error
    expect(read).to eq(%w[u1 u2])
  end
end

RSpec.describe "The caller's fiber storage after a callback", :python do
  include_context "with a key in the caller's fiber storage"

  it "reaches no later caller's callback, and neither does a key the callback set" do
    script({ fields: { answer: "Paris" } })

    metric = lambda do |_example, _prediction|
      read << [Fiber[:app_user], Fiber[:scratch]]
      Fiber[:scratch] = "left"
      true
    end

    evaluate = DSPyRb::Evaluate[devset:, metric:, num_threads: 1]
    predict = DSPyRb::Predict["question -> answer"]

    as_user("u1") { evaluate.call(predict) }

    Fiber.new(storage: {}) { evaluate.call(predict) }.resume

    expect(read).to eq([["u1", nil], ["u1", nil], [nil, nil], [nil, nil]])
  end
end
