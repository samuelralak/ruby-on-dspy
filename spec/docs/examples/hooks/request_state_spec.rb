# frozen_string_literal: true

require "yaml"
require_relative "../../../support/docs/run"

RSpec.describe "docs/examples/hooks/request_state.rb" do
  before { Docs::Records.reset }

  it "has its tool search the request's account's articles, on a thread of the gem's own" do
    fixtures = File.join(Support::ROOT, "spec", "fixtures", "docs", "examples")
    fixture = YAML.safe_load_file(File.join(fixtures, "hooks", "request_state.yml"))
    loads = fixture.fetch("loads").map { File.join(Docs::Run::EXAMPLES, _1) }

    Docs::Run.new(File.join(Docs::Run::EXAMPLES, "hooks", "request_state.rb"), fixture.fetch("answers"), loads:).printed

    expect(Docs::Records.searches).to eq([%w[Acme charged]])
  end
end
