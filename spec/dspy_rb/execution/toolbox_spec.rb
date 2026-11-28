# frozen_string_literal: true

RSpec.describe DSPyRb::Execution::Toolbox do
  def asked(tool, **args) = DSPyRb::Wire::ToolCall.new(id: 1, request: 2, tool:, args:)

  it "calls the tool DSPy names with the arguments it parsed, and the declared default of each it left out" do
    box = described_class.new([Support::Programs::SearchDocs.new])

    expect(box.call(asked("search_docs", query: "tides", raw: [1])))
      .to eq(value: { query: "tides", limit: 5, raw: [1] })
  end

  it "calls the last tool of a name, as DSPy keeps the last in its table" do
    first = Support::Programs::Lookup.new
    last = Class.new(Support::Programs::Lookup) { tool_name("lookup").then { def call(key:) = "last #{key}" } }.new

    expect(described_class.new([first, last]).call(asked("lookup"))).to eq(value: "last Paris")
  end

  it "takes no callback but a tool's" do
    metric = DSPyRb::Wire::MetricCall.new(id: 1, request: 2, example: { record: {} }, prediction: {})

    expect { described_class.new([]).call(metric) }.to raise_error(DSPyRb::Error, "a ReAct takes no metric callback")
  end
end
