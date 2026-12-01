# frozen_string_literal: true

RSpec.describe DSPyRb::Execution::Toolbox do
  def asked(tool, **args)
    DSPyRb::Wire::ToolCall.new(id: 1, request: 2, tool:, args:)
  end

  it "calls the tool DSPy names with the arguments it parsed, and the declared default of each it left out" do
    box = described_class.new([Support::Programs::SearchDocs.new])

    expect(box.call(asked("search_docs", query: "tides", raw: [1])))
      .to eq(query: "tides", limit: 5, raw: [1])
  end

  it "calls the last tool of a name, as DSPy keeps the last in its table" do
    first = Support::Programs::Lookup.new
    last = Class.new(Support::Programs::Lookup) do
      tool_name "lookup"

      def call(key:)
        "last #{key}"
      end
    end.new

    expect(described_class.new([first, last]).call(asked("lookup"))).to eq("last Paris")
  end

  it "takes no callback but a tool's" do
    metric = DSPyRb::Wire::MetricCall.new(id: 1, request: 2, given: 2, example: { record: {} }, prediction: {})

    expect { described_class.new([]).call(metric) }.to raise_error(DSPyRb::Error, "a ReAct takes no metric callback")
  end
end

RSpec.describe DSPyRb::Execution::Toolbox, "with a tool's own dependencies" do
  it "calls a tool made with the objects it needs, as dry-initializer makes it" do
    indexed = Class.new(DSPyRb::Tool) do
      extend Dry::Initializer

      option :index

      tool_name "indexed"
      arg :query, String

      def call(query:)
        index.fetch(query)
      end
    end

    asked = DSPyRb::Wire::ToolCall.new(id: 1, request: 2, tool: "indexed", args: { query: "tides" })

    expect(described_class.new([indexed.new(index: { "tides" => "two a day" })]).call(asked)).to eq("two a day")
  end
end
