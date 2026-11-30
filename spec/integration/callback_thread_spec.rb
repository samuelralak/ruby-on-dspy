# frozen_string_literal: true

RSpec.describe "A metric DSPy calls back", :python do
  let(:devset) { [DSPyRb::Example[question: "q", answer: "Paris"].with_inputs(:question)] }

  # A plain recursion, which a fiber's stack ends near 1,350 frames and a thread's near 10,000.
  def walk(depth)
    depth.zero? ? 0 : 1 + walk(depth - 1)
  end

  # The async gem runs its reactor only on a blocking fiber (async 2.36.0, lib/async/scheduler.rb:484).
  it "runs on a blocking fiber, with a thread's stack" do
    script({ fields: { answer: "Paris" } })

    seen = []

    metric = lambda do |_example, _prediction|
      seen << Fiber.current.blocking? << walk(5_000)
      true
    end

    DSPyRb::Evaluate[devset:, metric:, num_threads: 1].call(DSPyRb::Predict["question -> answer"])

    expect(seen).to eq([true, 5_000])
  end
end

RSpec.describe "A tool DSPy calls back", :python do
  def turn(match, name, **args)
    { match:, fields: { next_thought: "Next.", tool_calls: { tool_calls: [{ name:, args: }] } } }
  end

  it "runs on a blocking fiber" do
    script(turn("Sunny", "submit", answer: "Sunny"), turn("", "lookup"))

    seen = []

    weather = Class.new(Support::Programs::Weather) do
      tool_name "lookup"

      define_method(:call) do |key:|
        seen << Fiber.current.blocking?
        super(key:)
      end
    end

    DSPyRb::ReAct["question -> answer", tools: [weather.new]].call(question: "Weather?")

    expect(seen).to eq([true])
  end
end
