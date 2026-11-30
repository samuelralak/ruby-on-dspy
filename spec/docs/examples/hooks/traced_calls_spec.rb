# frozen_string_literal: true

require "yaml"
require_relative "../../../support/docs/run"

RSpec.describe "docs/examples/hooks/traced_calls.rb" do
  before { Docs::OpenTelemetry.reset }

  it "traces each model call as a span inside the work that made it, and hands OpenTelemetry no error" do
    fixtures = File.join(Support::ROOT, "spec", "fixtures", "docs", "examples")
    fixture = YAML.safe_load_file(File.join(fixtures, "hooks", "traced_calls.yml"))
    loads = fixture.fetch("loads").map { File.join(Docs::Run::EXAMPLES, _1) }

    Docs::Run.new(File.join(Docs::Run::EXAMPLES, "hooks", "traced_calls.rb"), fixture.fetch("answers"), loads:).printed

    spans = Docs::OpenTelemetry.finished_spans.map { [_1.name, _1.parent&.name, _1.kind, _1.attributes] }

    expect(spans).to eq(
      [
        ["model call", "summarize ticket", :client, { "dspy_rb.model" => "dummy" }],
        ["summarize ticket", nil, :internal, {}]
      ]
    )
    expect(Docs::OpenTelemetry.errors).to be_empty
  end
end
