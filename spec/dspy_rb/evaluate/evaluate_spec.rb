# frozen_string_literal: true

require "delegate"
require "open3"

RSpec.describe DSPyRb::Evaluate, "given what it cannot take" do
  it "refuses a misspelled option, one only a call takes, or one of another type, naming the call" do
    expect { described_class[devset: [], num_thread: 2] }
      .to raise_error(DSPyRb::Error, "DSPyRb::Evaluate takes no num_thread")

    expect { described_class[devset: [], callback_metadata: {}] }
      .to raise_error(DSPyRb::Error, "DSPyRb::Evaluate takes no callback_metadata")

    expect { described_class[devset: [], num_threads: "8"] }
      .to raise_error(DSPyRb::Error, "DSPyRb::Evaluate cannot take num_threads as given")
  end

  it "refuses a metric that takes no call, made with one or called with one" do
    devset = [DSPyRb::Example[question: "?"].with_inputs(:question)]

    expect { described_class[devset:, metric: 5] }
      .to raise_error(DSPyRb::Error, "a metric takes call: an Integer does not")

    expect { described_class[devset:].call(DSPyRb::Predict["q -> a"], metric: 5) }
      .to raise_error(DSPyRb::Error, "a metric takes call: an Integer does not")
  end
end

RSpec.describe DSPyRb::Evaluate, "subclassed" do
  it "names the subclass where its options, its call's overrides or its program are refused" do
    stub_const("Scoring", Class.new(described_class))
    scoring = Scoring[devset: [], metric: ->(*) { 1 }]

    expect { Scoring.new([], nil, "x") }.to raise_error(DSPyRb::Error, "Scoring.new cannot take the value given")
    expect { Scoring[devset: [], num_thread: 4] }.to raise_error(DSPyRb::Error, "Scoring takes no num_thread")

    expect { scoring.call(DSPyRb::Predict["q -> a"], num_thread: 4) }
      .to raise_error(DSPyRb::Error, "Scoring#call takes no num_thread")

    expect { scoring.call(5) }.to raise_error(DSPyRb::Error, /\AScoring#call scores a DSPyRb::Predict/)
  end
end

RSpec.describe DSPyRb::Evaluate, "as it is made" do
  it "takes a devset of Examples alone, refusing any other by place and class" do
    expect { described_class[devset: [{ question: "a secret" }]] }
      .to raise_error(DSPyRb::Error, "examples come as an Array of DSPyRb::Example: item 0 is a Hash")

    expect { described_class.new([{}], nil, DSPyRb::Wire::EvaluateOptions.new({})) }
      .to raise_error(DSPyRb::Error, /item 0/)
  end

  it "declares DSPy's own options, for itself and for its call, no more and no fewer" do
    signatures = <<~PYTHON
      import inspect, json, dspy
      def names(method):
          return [n for n, p in inspect.signature(method).parameters.items() if n != "self" and p.kind != p.VAR_KEYWORD]
      print(json.dumps([names(dspy.Evaluate.__init__), names(dspy.Evaluate.__call__)]))
    PYTHON
    python, status = Open3.capture2(DSPyRb::Setup::Environment.python, "-I", "-c", signatures)
    made = [:devset, :metric, *DSPyRb::Wire::EvaluateOptions.attribute_names]
    called = described_class.instance_method(:call).parameters.map(&:last).first(3)

    expect(status).to be_success
    called += DSPyRb::Wire::EvaluateOverrides.attribute_names

    expect([made, called].map { _1.map(&:to_s) }).to eq(JSON.parse(python))
  end
end

RSpec.describe DSPyRb::Evaluate, "called wrongly" do
  it "refuses a program it cannot score, an option only its making takes, or a call with no metric" do
    evaluate = described_class[devset: [DSPyRb::Example[question: "?"].with_inputs(:question)]]
    holding = Object.new.tap { _1.instance_variable_set(:@steps, [DSPyRb::Predict["q -> a"]]) }

    expect { evaluate.call(holding, metric: ->(*) { 1 }) }.to raise_error(
      DSPyRb::Error,
      "DSPyRb::Evaluate#call scores a DSPyRb::Predict, its kinds or a Module, not an Object"
    )

    expect { evaluate.call(DSPyRb::Predict["q -> a"], metric: ->(*) { 1 }, failure_score: 0.5) }
      .to raise_error(DSPyRb::Error, "DSPyRb::Evaluate#call takes no failure_score")

    expect { evaluate.call(DSPyRb::Predict["q -> a"]) }.to raise_error(DSPyRb::Error, /no metric/)
  end
end

RSpec.describe DSPyRb::Evaluate, "on a host" do
  include Support::EvaluatingHost

  it "sends the predictor, the devset and the metric by its name, and DSPy's two sets of options apart" do
    evaluate = described_class[devset:, metric: method(:scored), num_threads: 8, save_as_json: Pathname("out.json")]

    evaluate.call(predict, num_threads: 2, save_as_csv: Pathname("out.csv"), callback_metadata: { run: "nightly" })

    expect(asked("evaluate").first.slice(:program, :devset, :metric, :options, :overrides, :component)).to match(
      program: { kind: "predict", fields: [{ name: "question", role: "input" }, { name: "answer", role: "output" }] },
      devset: devset.map { _1.wire.to_h },
      metric: include(ruby: "scored"),
      options: { num_threads: 8, save_as_json: File.expand_path("out.json") },
      overrides: { num_threads: 2, save_as_csv: File.expand_path("out.csv"), callback_metadata: { run: "nightly" } }
    )
  end

  it "gives DSPy's score, and each example given with its prediction and its score, in order" do
    result = described_class[devset:, metric: method(:scored)].call(predict)

    expect(result.score).to eq(50.0)
    expect(result.results.map { |example, prediction, score| [example, prediction.answer, score] })
      .to eq([[devset[0], "ok", 1], [devset[1], "ok", 0]])
  end
end

RSpec.describe DSPyRb::Evaluate, "on a host, with a metric object or a Proc" do
  include Support::EvaluatingHost

  it "takes a metric's Prediction as its score, and names a Proc and an object as Python names theirs" do
    stub_const(
      "Judges::Halving",
      Class.new do
        def call(*)
          DSPyRb::Prediction[score: 0.5, feedback: "half"]
        end
      end
    )

    halved = described_class[devset:, metric: Judges::Halving.new].call(predict)

    described_class[devset:, metric: ->(*) { 1 }].call(predict)

    expect([halved.score, halved.results.first.last.feedback]).to eq([50.0, "half"])
    expect(asked("evaluate").map { _1[:metric][:ruby] }).to eq(%w[Halving <lambda>])
  end
end

RSpec.describe DSPyRb::Evaluate, "with one of DSPy's metrics, on a host" do
  include Support::EvaluatingHost

  it "sends the metric by its name and options, and calls no Ruby back for it" do
    result = described_class[devset:, metric: DSPyRb::Metric.answer_exact_match(frac: 0.5)].call(predict)

    expect(result.results.map(&:last)).to eq([true, true])
    expect(asked("evaluate").first[:metric]).to eq(name: "answer_exact_match", frac: 0.5)
  end
end

RSpec.describe DSPyRb::Evaluate, "on a host, with a Ruby metric wrapping one of DSPy's" do
  include Support::EvaluatingHost

  # Each answers DSPy's exact match's description, as a delegator, a decorator or a subclass does, and halves it.
  let(:wrappers) do
    stub_const("Judges::Delegated", Class.new(SimpleDelegator) { define_method(:call) { |*| 0.5 } })
    stub_const("Judges::Subclassed", Class.new(DSPyRb::Metric) { define_method(:call) { |*| 0.5 } })

    stub_const(
      "Judges::Decorated",
      Struct.new(:metric) do
        def description
          metric.description
        end

        def call(*)
          0.5
        end
      end
    )

    [Judges::Delegated, Judges::Decorated].map { _1.new(DSPyRb::Metric.answer_exact_match) } <<
      Judges::Subclassed.answer_exact_match
  end

  it "calls each back as Ruby's, given to Evaluate or to its call, never sending it as DSPy's" do
    scores = [described_class[devset:, metric: wrappers[0]].call(predict).score]

    scores << described_class[devset:].call(predict, metric: wrappers[1]).score
    scores << described_class[devset:, metric: wrappers[2]].call(predict).score

    expect(scores).to eq([50.0, 50.0, 50.0])
    expect(asked("evaluate").map { _1[:metric][:ruby] }).to eq(%w[Delegated Decorated Subclassed])
  end
end

RSpec.describe DSPyRb::Evaluate, "on a host, called with its own devset, metric or options" do
  include Support::EvaluatingHost

  it "sends a call's own devset and metric in place of the evaluate's, as DSPy's call takes them" do
    other = [DSPyRb::Example[question: "Third?", answer: "ok"].with_inputs(:question)]

    result = described_class[devset:, metric: ->(*) { 0 }].call(predict, devset: other, metric: method(:scored))

    sent = asked("evaluate").first

    expect(sent.slice(:devset, :metric)).to match(devset: [other[0].wire.to_h], metric: include(ruby: "scored"))
    expect(result.results.map { |example, _, score| [example, score] }).to eq([[other[0], 1]])
  end

  it "leaves out an option given as nil, made or called, so DSPy's own default holds" do
    described_class[devset:, metric: method(:scored), num_threads: nil].call(predict, display_progress: nil)

    expect(asked("evaluate").first.slice(:options, :overrides)).to eq(options: {}, overrides: {})
  end
end

RSpec.describe DSPyRb::Evaluate, "on a host, given a Module" do
  include Support::EvaluatingHost

  it "sends a Module as a Ruby program, by its class's own name" do
    stub_const(
      "Programs::Answering",
      Class.new(DSPyRb::Module) do
        def forward(**)
          DSPyRb::Prediction[answer: "ok"]
        end
      end
    )

    described_class[devset:, metric: method(:scored)].call(Programs::Answering.new)

    expect(asked("evaluate").first.slice(:program, :component)).to eq(program: { ruby: "Answering" })
  end

  it "names a Module that holds predictors and nothing more, never describing it as a compile does" do
    allow(DSPyRb::Execution::Program).to receive(:new).and_call_original

    described_class[devset:, metric: method(:scored)].call(Support::Programs::Answering.new)

    expect(asked("evaluate").first[:program]).to eq(ruby: "Answering")
    expect(DSPyRb::Execution::Program).not_to have_received(:new)
  end
end

RSpec.describe DSPyRb::Evaluate, "on a host, with a metric that calls a predictor or raises" do
  include Support::EvaluatingHost

  it "counts the calls of a metric's own predictor in its spend, after the evaluate's own" do
    judge = DSPyRb::Predict["question -> verdict"]
    metric = ->(example, _) { judge.call(question: example[:question]).verdict == "ok" ? 1 : 0 }

    result = described_class[devset:, metric:].call(predict)

    expect(result.spend.calls.map(&:instruction)).to eq(["Described by the host."] * 3)
    expect(asked("call").map { _1[:within] }).to eq([101, 102])
  end

  it "answers a metric that raises as an error DSPy scores, and raises DSPy's own error for a failed evaluate" do
    result = described_class[devset:, metric: ->(*) { raise ArgumentError, "no verdict" }].call(predict)
    raised = asked("raised").map { _1[:error].slice(:ruby_class, :fatal) }

    expect(raised).to eq([{ ruby_class: "ArgumentError", fatal: false }] * 2)
    expect(result.results.map(&:last)).to eq([0, 0])

    expect { described_class[devset: [], metric: method(:scored)].call(predict) }
      .to raise_error(DSPyRb::DSPyError, "ValueError: devset is empty")
  end
end

RSpec.describe DSPyRb::Evaluate, "on a host, within a program" do
  include Support::EvaluatingHost

  it "names the predictor it scores as the program does, and adds its spend to the program's" do
    evaluate = described_class[devset:, metric: method(:scored)]

    program = Class.new(DSPyRb::Module) do
      define_method(:initialize) { super().tap { @answer = DSPyRb::ChainOfThought["question -> answer"] } }

      define_method(:forward) { DSPyRb::Prediction[score: evaluate.call(@answer).score] }
    end

    prediction = program.new.call

    expect([prediction.score, prediction.spend.calls.size]).to eq([50.0, 1])
    expect(asked("evaluate").first[:component]).to eq("answer.predict")
  end
end

RSpec.describe DSPyRb::Evaluate, "run by DSPy", :one_python do
  let(:exact) { ->(example, prediction) { example[:answer] == prediction.answer } }

  it "scores a predictor on DSPy's threads, its Ruby metric's judge calls counted in its spend" do
    script({ match: "verdict", fields: { verdict: "yes" } }, { fields: { answer: "Paris" } })

    devset = %w[Paris Rome Paris Lima].each_with_index.map do |answer, n|
      DSPyRb::Example[question: "Capital #{n}?", answer:].with_inputs(:question)
    end

    judge = DSPyRb::Predict["question, answer -> verdict"]
    metric = ->(example, prediction) { judge.call(**example.inputs.to_h, answer: prediction.answer).verdict == "yes" }
    judged = ->(example, prediction) { metric.call(example, prediction) && exact.call(example, prediction) }

    result = described_class[devset:, metric: judged, num_threads: 2].call(DSPyRb::Predict["question -> answer"])

    expect([result.score, result.results.map(&:last)]).to eq([50.0, [true, false, true, false]])
    expect([result.spend.calls.size, result.spend.unrecorded, result.spend.running]).to eq([8, 0, 0])
  end

  it "scores a Ruby program, called back on each example, its rows keeping its reasoning, its calls in its spend" do
    script({ match: "answer", fields: { reasoning: "It is.", answer: "Paris" } }, { fields: { query: "capital" } })

    devset = [DSPyRb::Example[question: "Capital of France?", answer: "Paris"].with_inputs(:question)]
    result = described_class[devset:, metric: exact].call(Support::Programs::Querying.new)
    row = result.results.first[1].to_h.transform_values(&:class)

    expect([result.score, row]).to eq([100.0, { reasoning: DSPyRb::Values::Reasoning, answer: String }])
    expect(result.spend.calls.map(&:component)).to eq(%w[query answer.predict])
  end
end

RSpec.describe DSPyRb::Evaluate, "run by DSPy with no LM configured", :one_python do
  let(:devset) { [DSPyRb::Example[question: "Paris", answer: "Paris"].with_inputs(:question)] }

  let(:exact) { ->(example, prediction) { example[:answer] == prediction.answer } }

  it "scores a Ruby program that makes no model call, as DSPy needs no LM for it" do
    result = without_lm { described_class[devset:, metric: exact].call(Support::Programs::Echoing.new) }

    expect([result.score, result.spend.calls]).to eq([100.0, []])
  end

  it "sends a predictor to score, each of whose rows DSPy fails for want of an LM, as DSPy runs it" do
    result = without_lm { described_class[devset:, metric: exact].call(DSPyRb::Predict["question -> answer"]) }

    expect(result.results.map { |example, prediction, score| [example, prediction.to_h, score] })
      .to eq([[devset[0], {}, 0]])
    expect([result.score, result.spend.calls]).to eq([0.0, []])
  end
end

RSpec.describe DSPyRb::Evaluate, "of a predictor whose own DummyLM's answers come as a list", :one_python do
  it "refuses a list in force too, which DSPy's judge would take its predictor's answers from, sending nothing" do
    script({ fields: { response: "Paris" } })

    example = DSPyRb::Example[question: "Capital of France?", response: "Paris"].with_inputs(:question)
    evaluate = described_class[devset: [example], metric: DSPyRb::Metric.semantic_f1]
    predictor = DSPyRb::Predict["question -> response", lm: DSPyRb::DummyLM[[{ response: "Paris" }]]]
    judge = DSPyRb::DummyLM[[{ plan: "Both name it.", recall: 1.0, precision: 0.5 }]]

    expect { DSPyRb.context(lm: judge) { evaluate.call(predictor) } }
      .to raise_error(DSPyRb::Error, /\Aan evaluate can't tell its predictor's DummyLM's list of answers from/)

    expect([predictor.lm.next_index, judge.next_index, recorded]).to eq([0, 0, []])
  end
end

RSpec.describe DSPyRb::Evaluate, "given examples with an input DSPy reserves", :one_python do
  let(:exact) { ->(example, prediction) { example[:answer] == prediction.answer } }

  it "refuses one by the kind of predictor it scores, naming the example, sending nothing" do
    script({ fields: { answer: "Paris" } })

    moved = { type: "content", content: "x" }
    rows = [
      [DSPyRb::Predict["question -> answer"], :config, 5, "takes no input named config"],
      [DSPyRb::ReAct["question -> answer", tools: []], :history, 5, "takes no input named history"],
      [DSPyRb::Predict["question, prediction -> answer"], :prediction, moved, "takes no prediction of type content"]
    ]

    rows.each do |program, name, value, refusal|
      devset = [DSPyRb::Example[question: "?"], DSPyRb::Example[question: "?", name => value]].map { _1.with_inputs(:question, name) }

      expect { described_class[devset:, metric: exact].call(program) }
        .to raise_error(DSPyRb::Error, /\Aan evaluate's example 1 #{refusal}/)
    end

    expect(recorded).to eq([])
  end
end

RSpec.describe DSPyRb::Evaluate, "of a Module given a History", :one_python do
  it "calls it back with each row's History, scoring as DSPy does" do
    thread = DSPyRb::History[messages: [{ message: "Where is my order?", reply: "It ships today." }]]
    devset = [DSPyRb::Example[message: "Which day?", thread:, reply: "Friday."].with_inputs(:message, :thread)] * 2
    exact = ->(example, prediction) { example[:reply] == prediction.reply }

    result = DSPyRb.context(lm: DSPyRb::DummyLM[[{ reply: "Friday." }] * 2]) do
      described_class[devset:, metric: exact].call(Support::Programs::Replying.new)
    end

    expect(result.score).to eq(100.0)
  end
end

RSpec.describe DSPyRb::Evaluate, "given examples with a History key that names no field" do
  it "refuses one before any row is sent, naming the example" do
    thread = DSPyRb::History[messages: [{ answer: "It ships today." }]]
    devset = [{}, { thread: }].map { DSPyRb::Example[message: "Which day?", **_1].with_inputs(:message, :thread) }

    expect { described_class[devset:, metric: ->(*) { 1 }].call(DSPyRb::Predict[Support::Programs::Conversation]) }
      .to raise_error(DSPyRb::Error, /\Aan evaluate's example 1's input thread.messages\[0\] has the key answer, /)
  end
end

RSpec.describe DSPyRb::Evaluate, "run by DSPy, its metric reading a decision bare", :one_python, :quiet do
  it "stops with the gem's refusal, where DSPy would score the example 0 and go on" do
    signature = Class.new(DSPyRb::Signature) do
      input :ticket
      output :urgent, DSPyRb::Types::Noul[true => "It is down."], desc: "Must a person act today?"
    end

    devset = [DSPyRb::Example[ticket: "Down.", urgent: true].with_inputs(:ticket)]
    metric = ->(example, prediction) { example[:urgent] == prediction.urgent }

    expect { DSPyRb.context(lm: DSPyRb::DummyLM[[{ urgent: { noul: 0.9 } }]]) { described_class[devset:, metric:].call(DSPyRb::Predict[signature]) } }
      .to raise_error(DSPyRb::BareDecision, /\Aurgent is a yes-or-no decision/)
  end
end
