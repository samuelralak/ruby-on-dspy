# frozen_string_literal: true

RSpec.shared_context "with two sums to propose for" do
  let(:trainset) do
    { "2+2" => "4", "3+3" => "6" }.map do |sum, answer|
      DSPyRb::Example[question: "What is #{sum}?", answer:].with_inputs(:question)
    end
  end

  let(:metric) { ->(example, prediction, _trace = nil) { example[:answer] == prediction.answer ? 1.0 : 0.0 } }

  before { Support.script }

  # Budgets set by hand, so auto is None: three candidates and the trials given, each scored on the whole valset.
  def proposed(student = Support::Programs::Answering.new, num_trials: 1, **options)
    optimizer = described_class[metric:, auto: nil, num_candidates: 3, **options]

    optimizer.compile(student, trainset:, valset: trainset, num_trials:, minibatch: false)
  end
end

RSpec.describe DSPyRb::MIPROv2, "calling models, by DSPy", :one_python, :quiet do
  include_context "with two sums to propose for"

  it "takes every call into the gates, listeners and spend, the proposer's on prompt_model, the rest on task_model" do
    seen = []
    noted = ->(place, id = nil) { seen << [place, DSPyRb.lm.kwargs[:temperature], id] }
    watched = { before_call: ->(pending) { noted[:gate, pending.id] }, on_call: ->(call) { noted[:listener, call.id] } }
    models = { prompt_model: Support.openai(temperature: 0.1), task_model: Support.openai(temperature: 0.3) }
    student = Class.new(Support::Programs::Answering) { define_method(:forward) { super(**_1).tap { noted[:forward] } } }
    scored = ->(*given) { metric.call(*given).tap { noted[:metric] } }
    compile = -> { proposed(student.new, metric: scored, init_temperature: 0.9, **models) }
    tuning = Class.new(DSPyRb::Module) { define_method(:forward) { DSPyRb::Prediction[tuned: compile.call] } }
    spent = DSPyRb.context(lm: Support.openai(temperature: 0.5), **watched) { tuning.new.call.spend.calls.map(&:id) }

    expect(seen.map { _1.first(2) }.uniq.sort).to eq(
      [[:forward, 0.3], [:gate, 0.1], [:gate, 0.3], [:gate, 0.9], [:listener, 0.3], [:listener, 0.5], [:metric, 0.3]]
    )
    expect(%i[gate listener].map { |place| seen.select { _1.first == place }.map(&:last) }).to all(match_array(spent))
    expect(spent.size).to eq(Support.recorded.size)
  end
end

RSpec.describe DSPyRb::MIPROv2, "stopped by a listener, by DSPy", :one_python, :quiet do
  include_context "with two sums to propose for"

  # A stop passes through optuna 4.9.0, which catches only Exception and KeyboardInterrupt (_optimize.py:211).
  it "stops the whole compile at once when a listener raises in a trial, so no later call is made" do
    counted = 0
    count = 0

    DSPyRb.context(on_call: ->(_) { counted += 1 }) { proposed(num_trials: 2, num_threads: 1) }

    # The first call of the first of two trials, each a call for each row.
    first = counted - (2 * trainset.size) + 1
    listener = ->(_) { raise "over budget" if (count += 1) == first }

    expect { DSPyRb.context(on_call: listener) { proposed(num_trials: 2, num_threads: 1) } }
      .to raise_error(RuntimeError, "over budget")

    expect(count).to eq(first)
  end
end

RSpec.describe DSPyRb::MIPROv2, "given nil for seed" do
  it "gives DSPy's None, an unseeded run" do
    allow(DSPyRb::Execution::Optimization).to receive(:new).and_return(spy)

    described_class[metric: ->(*) { 1.0 }, seed: nil].compile(DSPyRb::Predict["question -> answer"], trainset: [])

    expect(DSPyRb::Execution::Optimization).to have_received(:new).with(have_attributes(none: ["seed"]), any_args)
  end
end

RSpec.describe DSPyRb::MIPROv2, "given program_aware_proposer: false" do
  it "keeps the program's source out of the compile, which carries it otherwise, as DSPy's proposer reads it" do
    optimizer = described_class[metric: ->(*) { 1.0 }]

    allow(DSPyRb::Execution::Optimization).to receive(:new).and_return(spy)

    [true, false].each { optimizer.compile(Support::Programs::Echoing.new, trainset: [], program_aware_proposer: _1) }

    expect(DSPyRb::Execution::Optimization).to have_received(:new)
      .with(any_args, hash_including(source: include("class Echoing"))).ordered
    expect(DSPyRb::Execution::Optimization).to have_received(:new).with(any_args, hash_including(source: nil)).ordered
  end
end
