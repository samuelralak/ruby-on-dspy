# frozen_string_literal: true

RSpec.describe "A list a forward adds to after its calls, bootstrapped", :one_python, :quiet do
  let(:seen) { [] }

  let(:metric) { ->(example, _, trace) { seen.push([example[:steps], *trace.map { _1[1][:steps] }]) && true } }

  let(:row) { DSPyRb::Example[question: "q", steps: ["given"]].with_inputs(:question, :steps) }

  # The trainset row's steps and each call's, as the metric sees them, then each demo's.
  def bootstrapped(program)
    lm = DSPyRb::DummyLM[{ "thought" => { thought: "Look." }, "answer" => { answer: "Paris" } }]
    compiled = DSPyRb.context(lm:) { DSPyRb::BootstrapFewShot[metric:].compile(program, trainset: [row]) }

    [*seen, compiled.demos.values.flatten.map { _1[:steps] }]
  end

  it "shows each call the list as it ended, as DSPy does, and leaves the trainset row as it was" do
    ended = %w[given Look. Paris]

    expect(bootstrapped(Support::Programs::Looping.new)).to eq([[["given"], ended, ended], [ended, ended]])
  end

  it "shows each call the list as it was given, when forward gives each call a copy" do
    expect(bootstrapped(Support::Programs::Looping.new(copied: true)))
      .to eq([[["given"], ["given"], %w[given Look.]], [["given"], %w[given Look.]]])
  end
end

RSpec.describe "A list a tool's own predictor takes, changed after its call", :one_python, :quiet do
  {
    "added to by forward" => [->(_) {}, ->(steps) { steps << "after" }, [["after"]]],
    "added to by a raising tool, put back by forward" => [->(steps) { raise "Lost" if steps << 1 }, :pop.to_proc, [[]]]
  }.each do |how, (in_tool, in_forward, shown)|
    it "shows the tool's call the list as forward ended it, #{how}, as DSPy does" do
      steps = []
      seen = []
      row = DSPyRb::Example[question: "q"].with_inputs(:question)
      metric = ->(_example, _prediction, trace) { seen.concat(trace.filter_map { _1[1][:steps] }) && true }

      lookup = Class.new(DSPyRb::Tool) do
        tool_name "lookup"

        define_method(:call) { DSPyRb::Predict["steps -> found"].call(steps:).found.tap { in_tool.call(steps) } }
      end

      turn = ->(name, **args) { { next_thought: "On.", tool_calls: { tool_calls: [{ name:, args: }] } } }

      script(
        { match: "Found.", fields: turn.call("submit", answer: "Paris") },
        { match: "Lost", fields: turn.call("submit", answer: "Paris") },
        { match: "`found`", fields: { found: "Found." } },
        { fields: turn.call("lookup") }
      )
      program = Support::Programs::Acting.new(lookup.new) { in_forward.call(steps) }

      DSPyRb::BootstrapFewShot[metric:].compile(program, trainset: [row])

      expect(seen).to eq(shown)
    end
  end
end

RSpec.describe "A list a forward adds to after its calls, evolved", :one_python, :quiet do
  it "refills each row's own list when Evaluate runs the rows at once, as GEPA reads them" do
    seen = Queue.new
    rows = %w[one two three].map { DSPyRb::Example[question: _1, steps: [_1]].with_inputs(:question, :steps) }
    reflection_lm = DSPyRb::DummyLM[{ "current_instruction" => { new_instruction: "Look." } }]

    metric = lambda do |_example, _prediction, _trace = nil, pred_name = nil, pred_trace = nil|
      seen << pred_trace.first[1][:steps] if pred_name
      0.0
    end

    DSPyRb.context(lm: DSPyRb::DummyLM[{ "thought" => { thought: "Look." }, "answer" => { answer: "Paris" } }]) do
      DSPyRb::GEPA[metric:, reflection_lm:, max_metric_calls: 6, num_threads: 3]
        .compile(Support::Programs::Looping.new, trainset: rows)
    end

    expect(Array.new(seen.size) { seen.pop }).to match_array(%w[one two three].map { [_1, "Look.", "Paris"] })
  end
end
