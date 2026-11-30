# frozen_string_literal: true

RSpec.shared_context "with gates that record what they are asked" do
  include Support::Programs

  let(:asked) { [] }

  let(:predict) { DSPyRb::Predict["question -> answer"] }

  let(:devset) { %w[q1 q2].map { DSPyRb::Example[question: _1, answer: "Paris"].with_inputs(:question) } }

  # Records each call it is asked as `name`, and lets it go.
  def letting(name = :gate)
    lock = Mutex.new

    ->(pending) { lock.synchronize { asked << [name, pending] } }
  end

  # Records each call it is asked as `name`, and refuses each whose count, from 1, `refuses` picks.
  def refusing(name = :gate, refuses = ->(_) { true })
    lock = Mutex.new

    lambda do |pending|
      count = lock.synchronize { asked.push([name, pending]).size }

      raise IOError, "over budget" if refuses.call(count)
    end
  end

  # What the block raised, and the provider's requests a moment on, so any sent after the refusal count too.
  def refused
    raised = begin
      yield
      nil
    rescue StandardError => e
      "#{e.class}: #{e.message}"
    end

    sleep 0.3

    [raised, recorded.size]
  end
end

RSpec.describe "A gate in force", :python do
  include_context "with gates that record what they are asked"

  before { script({ fields: { answer: "Paris" } }) }

  it "is given each model call before it is sent, as it will go, its listeners taking the call by the same id" do
    calls = []

    DSPyRb.context(before_call: letting, on_call: ->(call) { calls << call }) do
      Support::Programs::Answering.new.call(question: "Capital of France?")
    end

    pending = asked.map(&:last)
    sent = calls.first.messages.reject { _1.role == "assistant" }

    expect(pending.map { [_1.id, _1.component, _1.model, _1.n] })
      .to eq([[calls.first.id, "answer", "openai/gpt-4.1-mini", 1]])
    expect([pending.first.messages, pending.first.settings]).to eq([sent, calls.first.settings])
    expect(recorded.size).to eq(1)
  end

  it "asks each gate in force outermost first, and only then is the call sent" do
    DSPyRb.context(before_call: letting(:outer)) do
      DSPyRb.context(before_call: letting(:inner)) { predict.call(question: "?") }
    end

    expect([asked.map(&:first), recorded.size]).to eq([%i[outer inner], 1])
  end
end

RSpec.describe "A gate in force over a DummyLM or DSPy's cache", :python do
  include_context "with gates that record what they are asked"

  before { script({ fields: { answer: "Paris" } }) }

  it "asks a DummyLM's calls too" do
    DSPyRb.context(lm: DSPyRb::DummyLM[[{ answer: "Rome" }]], before_call: letting) do
      expect(predict.call(question: "?").answer).to eq("Rome")
    end

    expect(asked.map { _2.model }).to eq(["dummy"])
  end

  it "asks a call DSPy's cache will answer" do
    cached = DSPyRb::LM["openai/gpt-4.1-mini", api_base: "#{Support.provider}/v1", model_type: "chat", num_retries: 0]
    question = "Capital of #{SecureRandom.uuid}?"
    calls = []

    DSPyRb.context(lm: cached, before_call: letting, on_call: ->(call) { calls << call }) do
      2.times { predict.call(question:) }
    end

    expect([asked.size, calls.map(&:cache_hit), recorded.size]).to eq([2, [false, true], 1])
  end
end

RSpec.describe "A gate that refuses", :python do
  include_context "with gates that record what they are asked"

  before { script({ fields: { answer: "Paris" } }) }

  it "ends the stack there, sends nothing, and the call raises the gate's own error" do
    outcome = refused do
      DSPyRb.context(before_call: letting(:outer)) do
        DSPyRb.context(before_call: refusing(:middle)) do
          DSPyRb.context(before_call: letting(:inner)) { predict.call(question: "?") }
        end
      end
    end

    expect([outcome, asked.map(&:first)]).to eq([["IOError: over budget", 0], %i[outer middle]])
  end
end

RSpec.describe "A gate that refuses within a ReAct or an evaluate", :python do
  include_context "with gates that record what they are asked"

  before { script({ fields: { answer: "Paris" } }) }

  it "stops a ReAct at its second call, after its first turn's tool ran" do
    turn = { next_thought: "Next.", tool_calls: { tool_calls: [{ name: "lookup", args: {} }] } }

    script({ fields: turn })

    agent = DSPyRb::ReAct["question -> answer", tools: [Support::Programs::Weather.new], max_iters: 3]
    second = refusing(:gate, ->(count) { count == 2 })

    expect(refused { DSPyRb.context(before_call: second) { agent.call(question: "?") } })
      .to eq(["IOError: over budget", 1])
  end

  it "stops an evaluate of a Module at its first call, so no row's call is sent" do
    evaluate = DSPyRb::Evaluate[devset:, metric: ->(_example, _prediction) { true }, num_threads: 1]

    expect(refused { DSPyRb.context(before_call: refusing) { evaluate.call(Support::Programs::Answering.new) } })
      .to eq(["IOError: over budget", 0])
    expect(asked.size).to eq(1)
  end
end

RSpec.describe "A gate that refuses within a Module called directly", :python do
  include_context "with gates that record what they are asked"

  before { script({ fields: { answer: "Paris" } }) }

  it "refuses its later calls too, though its forward rescues every error" do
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

    second = refusing(:gate, ->(count) { count == 2 })

    expect(refused { DSPyRb.context(before_call: second) { rescuing.call(question: "?") } })
      .to eq(["IOError: over budget", 1])
    expect(asked.size).to eq(2)
  end
end

RSpec.describe "A gate that makes a model call", :python do
  include_context "with gates that record what they are asked"

  before { script({ fields: { answer: "Paris" } }) }

  it "is refused that call, and its error refuses the call it was asked of" do
    asking = ->(_pending) { predict.call(question: "inner") }

    expect(refused { DSPyRb.context(before_call: asking) { predict.call(question: "?") } })
      .to eq(["DSPyRb::Error: a gate cannot make model calls", 0])
  end
end

RSpec.describe "A gate that gives no answer within the bound", :python do
  include_context "with gates that record what they are asked"

  before do
    stub_const("DSPyRb::Runtime::Channel::Gate::BOUND", 0.3)
    script({ fields: { answer: "Paris" } })
  end

  # Answers only after the bound has passed, and records that its code ran to the end.
  let(:hung) do
    lambda do |pending|
      sleep 0.8
      asked << [:returned, pending]
    end
  end

  it "has the call refused unsent, the whole evaluate stopping with the gem's error, and its own code run on" do
    evaluate = DSPyRb::Evaluate[devset:, metric: ->(_example, _prediction) { true }, num_threads: 1]

    expect(refused { DSPyRb.context(before_call: hung) { evaluate.call(Support::Programs::Answering.new) } })
      .to eq(["DSPyRb::Error: a gate gave no answer within 0.3 s; the call was not sent", 0])
    expect { wait_until(2) { asked.any? } }.not_to raise_error
  end
end

RSpec.shared_context "with a listener that records every call" do
  include_context "with gates that record what they are asked"

  let(:calls) { Queue.new }

  let(:listening) { ->(call) { calls << call } }

  before { script({ fields: { answer: "Paris" } }) }

  # The calls the listener took, once `count` have come.
  def taken(count)
    wait_until(3) { calls.size >= count }

    Array.new(calls.size) { calls.pop }
  end
end

RSpec.describe "A call a gate refuses, as its listeners take it", :python do
  include_context "with a listener that records every call"

  it "comes once as unsent, after its gates return, by the id an outer gate that let it go was given" do
    outcome = refused do
      DSPyRb.context(on_call: listening, before_call: letting(:outer)) do
        DSPyRb.context(before_call: refusing(:inner)) { predict.call(question: "Capital of France?") }
      end
    end

    held = asked.first.last
    unsent, = taken(1)

    expect([outcome, [unsent.id, unsent.outcome, unsent.cost, unsent.usage, unsent.messages]])
      .to eq([["IOError: over budget", 0], [held.id, "unsent", 0.0, nil, held.messages]])
  end

  it "leaves the gate's error the one a Module raises, though a listener raises at the unsent call" do
    rescuing = program do
      def forward(question:)
        @answer.call(question:)
      rescue StandardError
        DSPyRb::Prediction[answer: "rescued"]
      end
    end

    tracer = ->(call) { raise ArgumentError, "tracer down" if call.outcome == "unsent" }

    expect(refused { DSPyRb.context(on_call: tracer, before_call: refusing) { rescuing.call(question: "?") } })
      .to eq(["IOError: over budget", 0])
  end
end

RSpec.describe "A gate that raises an error outside StandardError, as its listeners take the call", :python do
  include_context "with a listener that records every call"

  it "ends a whole evaluate at its first call as a refusal does, the call coming once as unsent" do
    abstract = lambda do |pending|
      asked << [:gate, pending]
      raise NotImplementedError, "no budget class"
    end

    evaluate = DSPyRb::Evaluate[devset:, metric: ->(_example, _prediction) { true }, num_threads: 1]

    raised = begin
      DSPyRb.context(on_call: listening, before_call: abstract) { evaluate.call(predict) }

      nil
    rescue NotImplementedError => e
      e.message
    end

    sleep 0.3

    expect([raised, asked.size, recorded.size]).to eq(["no budget class", 1, 0])
    expect(taken(1).map { [_1.id, _1.outcome] }).to eq([[asked.first.last.id, "unsent"]])
  end
end

RSpec.describe "A call a Timeout overtakes after its gates let it go, as its listeners take it", :python do
  include_context "with a listener that records every call"

  it "comes as unsent once a gate the caller's Timeout left running returns" do
    # Python started, so the Timeout below lands while the gate runs.
    predict.call(question: "warm")
    script({ fields: { answer: "Paris" } })

    slow = lambda do |pending|
      sleep 0.5
      asked << [:slow, pending]
    end

    calling = -> { DSPyRb.context(on_call: listening, before_call: slow) { predict.call(question: "?") } }

    expect { Timeout.timeout(0.2) { calling.call } }.to raise_error(Timeout::Error)

    expect(taken(1).map { [_1.id, _1.outcome] }).to eq([[asked.first.last.id, "unsent"]])
    expect(recorded.size).to eq(0)
  end
end

RSpec.describe "A call a sibling's refusal overtakes after its gates let it go, as its listeners take it", :python do
  include_context "with a listener that records every call"

  it "comes as unsent when the refusal stops the evaluate both rows were in" do
    started = Queue.new

    # q2's gate lets its call go only once q1's refusal is reported, its cancel already written.
    sibling = lambda do |pending|
      if pending.messages.last.text.include?("q2")
        started << :asked
        next wait_until(2) { calls.size == 1 }
      end

      started.pop(timeout: 2)
      raise IOError, "over budget"
    end

    evaluate = DSPyRb::Evaluate[devset:, metric: ->(_example, _prediction) { true }, num_threads: 2]

    expect(refused { DSPyRb.context(on_call: listening, before_call: sibling) { evaluate.call(predict) } })
      .to eq(["IOError: over budget", 0])
    expect(taken(2).map(&:outcome)).to eq(%w[unsent unsent])
  end
end

RSpec.describe "A call whose gates answer past the bound, as its listeners take it", :python do
  include_context "with a listener that records every call"

  it "comes as unsent only once the gates return, so any hold they took then is released" do
    stub_const("DSPyRb::Runtime::Channel::Gate::BOUND", 0.3)

    events = Queue.new

    holding = lambda do |pending|
      sleep 0.6
      events << [:held, pending.id]
    end

    releasing = ->(call) { events << [:released, call.id] if call.outcome == "unsent" }

    expect(refused { DSPyRb.context(on_call: releasing, before_call: holding) { predict.call(question: "?") } })
      .to eq(["DSPyRb::Error: a gate gave no answer within 0.3 s; the call was not sent", 0])
    expect { wait_until(3) { events.size == 2 } }.not_to raise_error

    held, released = Array.new(2) { events.pop }

    expect([held.first, released.first, held.last]).to eq([:held, :released, released.last])
  end
end

RSpec.describe "Calls their gates let go, as their listeners take them", :python do
  include_context "with a listener that records every call"

  let(:devset) { %w[q1 q2 q3 q4].map { DSPyRb::Example[question: _1, answer: "Paris"].with_inputs(:question) } }

  it "each come once, as sent, by the id their gates were given, under an evaluate on two threads" do
    DSPyRb.context(on_call: listening, before_call: letting) do
      DSPyRb::Evaluate[devset:, metric: ->(_example, _prediction) { true }, num_threads: 2].call(predict)
    end

    reported = taken(4)

    expect(reported.map(&:id)).to match_array(asked.map { _2.id })
    expect(reported.map(&:outcome).uniq).to eq(["completed"])
  end
end

RSpec.describe "The default gate", :python do
  include_context "with gates that record what they are asked"

  before { script({ fields: { answer: "Paris" } }) }

  after { DSPyRb.config.before_call = nil }

  it "is asked of every call made where no context sets a gate: a predictor's, a direct one, one under an LM alone" do
    DSPyRb.config.before_call = letting(:default)

    predict.call(question: "?")
    Support.openai.call("Say hello.")

    DSPyRb.context(lm: Support.openai(temperature: 0.5)) { predict.call(question: "?") }

    expect([asked.map(&:first), recorded.size]).to eq([%i[default default default], 3])
  end

  it "refuses, set to, any call made where no context sets a gate, and none where one does" do
    DSPyRb.config.before_call = refusing(:default)

    expect(refused { predict.call(question: "?") }).to eq(["IOError: over budget", 0])

    DSPyRb.context(before_call: letting(:own)) { predict.call(question: "?") }

    expect(asked.map(&:first)).to eq(%i[default own])
  end
end
