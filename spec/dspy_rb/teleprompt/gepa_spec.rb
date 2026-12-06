# frozen_string_literal: true

RSpec.shared_context "with two sums to evolve" do
  let(:trainset) do
    { "2+2" => "4", "3+3" => "6" }.map do |sum, answer|
      DSPyRb::Example[question: "What is #{sum}?", answer:].with_inputs(:question)
    end
  end

  # The first row right, the second wrong, and a reflection's new instruction.
  let(:lm) do
    DSPyRb::DummyLM[
      { "current_instruction" => { new_instruction: "Add." }, "2+2" => { answer: "4" }, "3+3" => { answer: "7" } }
    ]
  end

  let(:asked) { [] }

  # A score, or a feedback where GEPA names the predictor it asks about, noting it and its trace's steps.
  let(:metric) do
    lambda do |example, prediction, _trace = nil, pred_name = nil, pred_trace = nil|
      score = example[:answer] == prediction.answer ? 1.0 : 0.0

      asked << [pred_name, pred_trace.map(&:first)] if pred_name
      pred_name ? DSPyRb::Prediction[score:, feedback: "#{pred_name}: add."] : score
    end
  end

  let(:student) { DSPyRb::Predict["question -> answer"] }

  def evolved(student = Support::Programs::Answering.new, **options)
    DSPyRb.context(lm:) do
      described_class[metric:, reflection_lm: lm, max_metric_calls: 4, **options].compile(student, trainset:)
    end
  end
end

RSpec.describe DSPyRb::GEPA, "giving its detailed results, by DSPy", :one_python, :quiet do
  include_context "with two sums to evolve"

  it "asks the metric about a predictor by name, and gives DSPy's to_dict, frozen, carried by copies as in DSPy" do
    compiled = evolved(track_stats: true, track_best_outputs: true)
    stats = compiled.detailed_results

    expect(asked.uniq).to eq([["answer", ["answer"]]])
    expect(stats.values_at(:val_subscores, :best_idx)).to eq([[{ "0" => 1.0, "1" => 0.0 }], 0])
    expect(stats[:best_outputs_valset]).to eq(%w[0 1].zip(%w[4 7].map { [[0, DSPyRb::Prediction[answer: _1]]] }).to_h)
    expect([stats, stats[:val_subscores].first].map(&:frozen?)).to eq([true, true])
    expect([compiled.dup, compiled.with_demos({}), Marshal.load(Marshal.dump(compiled))].map(&:detailed_results))
      .to eq([stats] * 3)
    expect([evolved, evolved(student)].map(&:detailed_results)).to eq([nil] * 2)
  end

  it "leaves its own checks to DSPy, which auto and gepa_kwargs reach" do
    expect { evolved(auto: "light") }.to raise_error(DSPyRb::DSPyError, /Exactly one of max_metric_calls/)
    expect { evolved(gepa_kwargs: { max_reflection_cost: 1.0 }) }.to raise_error(DSPyRb::DSPyError, /max_reflection/)
  end

  # gepa scores the seed on the valset before it loads a state (gepa 0.1.4, core/engine.py:630-640).
  it "keeps its state in log_dir, from which a second compile resumes, and takes nil for seed as None" do
    Dir.mktmpdir do |folder|
      calls = []
      first = evolved(log_dir: folder, seed: nil, track_stats: true)
      again = DSPyRb.context(on_call: ->(call) { calls << call.component }) { evolved(log_dir: folder) }

      expect(first.detailed_results.values_at(:log_dir, :seed)).to eq([folder, nil])
      expect([calls, again.instructions]).to eq([%w[answer answer], first.instructions])
    end
  end
end

RSpec.describe DSPyRb::GEPA, "calling models, by DSPy", :one_python, :quiet do
  include_context "with two sums to evolve"

  before { Support.script }

  it "takes every call into the gates, listeners and spend, with DSPyRb.lm right in the metric and its own calls" do
    seen = []
    judge = DSPyRb::Predict["question, answer -> verdict"]
    reflection_lm = Support.openai(temperature: 1.0)
    noted = ->(place, id = nil) { seen << [place, DSPyRb.lm.kwargs[:temperature], id] }

    # The metric's own calls, on the LM DSPy has in force there and on a copy of it.
    judged = lambda do |example, *|
      noted[:metric]
      judge.call(question: example[:question], answer: "x")

      DSPyRb.context(lm: DSPyRb.lm.copy(temperature: 0.7)) { judge.call(question: example[:question], answer: "x") }

      0.0
    end

    # A program compiling in its forward, whose spend then holds the compile's.
    compile = -> { described_class[metric: judged, reflection_lm:, max_metric_calls: 4].compile(student, trainset:) }
    tuning = Class.new(DSPyRb::Module) { define_method(:forward) { DSPyRb::Prediction[tuned: compile.call] } }
    watched = { before_call: ->(pending) { noted[:gate, pending.id] }, on_call: ->(call) { noted[:listener, call.id] } }
    spent = DSPyRb.context(lm: Support.openai(temperature: 0.5), **watched) { tuning.new.call.spend.calls.map(&:id) }

    expect(seen.map { _1.first(2) }.uniq.sort)
      .to eq([[:gate, 0.5], [:gate, 0.7], [:gate, 1.0], [:listener, 0.5], [:listener, 0.7], [:metric, 0.5]])
    expect(%i[gate listener].map { |place| seen.select { _1.first == place }.map(&:last) }).to all(match_array(spent))
  end
end

RSpec.describe DSPyRb::GEPA, "stopped by a listener, by DSPy", :one_python, :quiet do
  include_context "with two sums to evolve"

  it "stops the whole compile at once when a listener raises, so no later call is made" do
    count = 0
    listener = ->(_) { raise "over budget" if (count += 1) == 3 }

    expect { DSPyRb.context(on_call: listener) { evolved(num_threads: 1) } }.to raise_error(RuntimeError, "over budget")
    expect(count).to eq(3)
  end
end

RSpec.describe DSPyRb::GEPA, "given a Pathname for log_dir" do
  it "sends the folder in full, as for a String" do
    allow(DSPyRb::Execution::Optimization).to receive(:new).and_return(spy)

    described_class[metric: ->(*) { 1.0 }, log_dir: Pathname("runs")].compile(DSPyRb::Predict["q -> a"], trainset: [])

    expect(DSPyRb::Execution::Optimization)
      .to have_received(:new).with(have_attributes(log_dir: File.expand_path("runs")), any_args)
  end
end
