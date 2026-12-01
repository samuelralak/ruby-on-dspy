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
