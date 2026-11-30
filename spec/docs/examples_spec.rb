# frozen_string_literal: true

require "yaml"
require_relative "../support/docs/run"

RSpec.describe "docs/examples" do
  examples = Docs::Run::EXAMPLES
  fixtures = File.join(Support::ROOT, "spec", "fixtures", "docs", "examples")

  Docs::Run.examples.each do |path|
    it "runs #{path} offline, printing what its fixture saves" do
      fixture = YAML.safe_load_file(File.join(fixtures, path.sub(/\.rb\z/, ".yml")))
      run = Docs::Run.new(File.join(examples, path), fixture.fetch("answers"))

      expect(run.printed).to eq(fixture.fetch("prints"))
    end
  end

  it "has an example for each fixture, so no saved output outlives its code" do
    stray = Dir.glob("**/*.yml", base: fixtures).map { _1.sub(/\.yml\z/, ".rb") } - Docs::Run.examples

    expect(stray).to be_empty
  end
end
