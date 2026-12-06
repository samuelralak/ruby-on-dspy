# frozen_string_literal: true

require "yaml"

RSpec.describe DSPyRb::Values::ToolCalls do
  it "keeps its class frozen through, and goes to YAML plain, a result's image as JSON carries it" do
    photo = DSPyRb::Values::Image.new(url: "https://example.com/a.png")
    results = { "tool_call_results" => [{ "value" => photo }] }
    calls = DSPyRb::Values::Types.frozen(described_class.new.replace("tool_call_results" => results))

    expect(calls).to be_a(described_class).and(be_frozen)
    expect(YAML.safe_load(YAML.dump(calls)))
      .to eq("tool_call_results" => { "tool_call_results" => [{ "value" => { "url" => photo.url } }] })
  end
end
