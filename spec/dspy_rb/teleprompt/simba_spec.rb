# frozen_string_literal: true

RSpec.describe DSPyRb::SIMBA, "calling models, by DSPy", :one_python, :quiet do
  let(:trainset) { [DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)] }

  # One step on the one row, run twice, then a candidate from the rule strategy alone (dspy/teleprompt/simba.py:82-84).
  def reflected(student, metric, **)
    described_class[metric:, bsize: 1, num_candidates: 2, max_steps: 1, max_demos: 0, **].compile(student, trainset:)
  end

  it "takes every call into the gates, listeners and spend, the rule's on prompt_model, a gate seeing each call's LM" do
    runs = 0
    seen = []
    student = Support::Programs::Answering.new

    # Its second run raises after its call, so DSPy gives the metric no prediction, and the runs' scores differ.
    allow(student).to receive(:forward).and_wrap_original do |forward, **inputs|
      forward.call(**inputs).tap { raise "a failed run" if (runs += 1) == 2 }
    end

    metric = ->(_, prediction) { prediction ? 1.0 : 0.0 }
    compile = -> { reflected(student, metric, num_threads: 1, prompt_model: Support.openai(temperature: 0.1)) }
    tuning = Class.new(DSPyRb::Module) { define_method(:forward) { DSPyRb::Prediction[tuned: compile.call] } }
    gate = ->(pending) { seen << [pending.id, DSPyRb.lm.kwargs[:rollout_id]] }

    Support.script({ match: "module_advice", fields: { module_advice: { answer: "Be brief." } } })

    spent = DSPyRb.context(lm: Support.openai, before_call: gate, on_call: ->(call) { seen << [call.id] }) do
      tuning.new.call.spend.calls.map(&:id)
    end

    # Each trial's call goes to a copy of its own (dspy/teleprompt/simba_utils.py:30).
    expect(seen.group_by(&:first).values.map(&:size).uniq).to eq([2])
    expect([seen.map(&:first).uniq.sort, Support.recorded.size]).to eq([spent.sort, spent.size])
    expect(seen.filter_map { _1[1] }).to eq([0, 1])
    expect(Support.recorded.map { JSON.parse(_1["body"]) }.grep(->(body) { body.to_s.include?("module_advice") }))
      .to contain_exactly(include("temperature" => 0.1))
  end
end

RSpec.describe DSPyRb::SIMBA, "over steps holding models", :one_python, :quiet do
  let(:trainset) { [DSPyRb::Example[question: "What is 2+2?", answer: "4"].with_inputs(:question)] }

  let(:scripted) { -> { DSPyRb::DummyLM[{ "What is 2+2?" => { query: "sum", reasoning: "Add.", answer: "4" } }] } }

  let(:simba) { described_class[metric: ->(*) { 1.0 }, bsize: 1, num_candidates: 2, max_steps: 1, max_demos: 0] }

  it "compiles a Module whose steps share one model, which DSPy's get_lm takes as the one model" do
    shared = scripted.call

    compiled = DSPyRb.context(lm: shared) { simba.compile(Support::Programs::Routed.new(shared, shared), trainset:) }

    expect(compiled.named_predictors.map { _2.lm }).to all(equal(shared))
  end

  it "raises DSPy's Multiple LMs for two DummyLMs of equal scripts, as DSPy's get_lm and Module#lm count objects" do
    program = Support::Programs::Routed.new(scripted.call, scripted.call)

    expect { DSPyRb.context(lm: scripted.call) { simba.compile(program, trainset:) } }
      .to raise_error(DSPyRb::DSPyError, /Multiple LMs/)
  end

  it "raises DSPy's Multiple LMs for two LMs of equal settings, as for DummyLMs" do
    program = Support::Programs::Routed.new(Support.openai, Support.openai)

    expect { DSPyRb.context(lm: scripted.call) { simba.compile(program, trainset:) } }
      .to raise_error(DSPyRb::DSPyError, /Multiple LMs/)
  end
end
