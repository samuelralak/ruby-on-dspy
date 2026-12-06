# frozen_string_literal: true

require "yaml"
require_relative "../support/docs/output"
require_relative "../support/docs/run"

RSpec.describe "docs/examples" do
  examples = Docs::Run::EXAMPLES
  fixtures = File.join(Support::ROOT, "spec", "fixtures", "docs", "examples")

  Docs::Run.examples.each do |path|
    it "runs #{path} offline, printing what its fixture saves" do
      fixture = YAML.safe_load_file(File.join(fixtures, path.sub(/\.rb\z/, ".yml")))
      loads = fixture.fetch("loads", []).map { File.join(examples, _1) }
      priced = fixture.fetch("priced", false)
      usage = fixture["usage"]
      quiet = fixture.fetch("quiet", false)
      run = Docs::Run.new(File.join(examples, path), fixture.fetch("answers"), priced:, usage:, loads:, quiet:)

      expect(Docs::Output.masked(run.printed)).to eq(Docs::Output.masked(fixture.fetch("prints")))
    end
  end

  it "has an example for each fixture, so no saved output outlives its code" do
    stray = Dir.glob("**/*.yml", base: fixtures).map { _1.sub(/\.yml\z/, ".rb") } - Docs::Run.examples

    expect(stray).to be_empty
  end
end
