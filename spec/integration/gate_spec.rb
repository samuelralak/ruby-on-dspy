# frozen_string_literal: true

RSpec.shared_context "with gates that record what they are asked" do
  include Support::Programs

  let(:asked) { [] }

  let(:predict) { DSPyRb::Predict["question -> answer"] }

  let(:devset) { %w[q1 q2].map { DSPyRb::Example[question: _1, answer: "Paris"].with_inputs(:question) } }

  # Records each call it is asked as `name`, and lets it go.
  def letting(name = :gate)
    lock = Mutex.new

    ->(outgoing) { lock.synchronize { asked << [name, outgoing] } }
  end

  # Records each call it is asked as `name`, and refuses each whose count, from 1, `refuses` picks.
  def refusing(name = :gate, refuses = ->(_) { true })
    lock = Mutex.new

    lambda do |outgoing|
      count = lock.synchronize { asked.push([name, outgoing]).size }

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

    outgoing = asked.map(&:last)
    sent = calls.first.messages.reject { _1.role == "assistant" }

    expect(outgoing.map { [_1.id, _1.component, _1.model, _1.n] })
      .to eq([[calls.first.id, "answer", "openai/gpt-4.1-mini", 1]])
    expect([outgoing.first.messages, outgoing.first.settings]).to eq([sent, calls.first.settings])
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
    asking = ->(_outgoing) { predict.call(question: "inner") }

    expect(refused { DSPyRb.context(before_call: asking) { predict.call(question: "?") } })
      .to eq(["DSPyRb::Error: a gate cannot make model calls", 0])
  end
end

RSpec.describe "A gate that gives no answer within the bound", :python do
  include_context "with gates that record what they are asked"

  before do
    stub_const("DSPyRb::Runtime::Channel::Callback::BOUND", 0.3)
    script({ fields: { answer: "Paris" } })
  end

  # Answers only after the bound has passed, and records that its code ran to the end.
  let(:hung) do
    lambda do |outgoing|
      sleep 0.8
      asked << [:returned, outgoing]
    end
  end

  it "has the call refused unsent, the whole evaluate stopping with the gem's error, and its own code run on" do
    evaluate = DSPyRb::Evaluate[devset:, metric: ->(_example, _prediction) { true }, num_threads: 1]

    expect(refused { DSPyRb.context(before_call: hung) { evaluate.call(Support::Programs::Answering.new) } })
      .to eq(["DSPyRb::Error: a gate gave no answer within 0.3 s; the call was not sent", 0])
    expect { wait_until(2) { asked.any? } }.not_to raise_error
  end
end
