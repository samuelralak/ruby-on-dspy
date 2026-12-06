# frozen_string_literal: true

require_relative "../../../support/docs/run"

RSpec.describe "docs/examples/hooks/stop_job.rb" do
  it "stops the job at a call of unknown cost, counting it as the whole budget" do
    examples = File.join(Docs::Run::EXAMPLES, "hooks")
    unpriced = { "openai/gpt-6-luna" => [{ summary: "Customer reports being charged twice for order 4521." }] }
    run = Docs::Run.new(File.join(examples, "stop_job.rb"), unpriced, loads: [File.join(examples, "model.rb")])

    expect(run.printed).to eq("1.0e-05\nover this job's budget\n")
  end
end
