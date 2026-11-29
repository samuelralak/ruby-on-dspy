# frozen_string_literal: true

# The conformance cases' Ruby side, which the rake tasks run outside rspec.
def conformance
  require_relative "../lib/dspy_rb"
  require_relative "../spec/support/conformance/conformance"

  DSPyRb.config.environment = Support::ENVIRONMENT
end

desc "Download the conformance cases' data files once, into tmp/conformance or DSPY_RB_CONFORMANCE_DATA"

task "conformance:fetch" do
  conformance
  Conformance::Fixtures.fetch(Conformance::CASES.flat_map(&:data).uniq)
end

desc "Run each conformance case that calls a model, and the per-shape smoke, on every provider: paid, under a $1 cap"

task "conformance:live" do
  conformance
  require_relative "../spec/support/conformance/ledger"
  require_relative "../spec/support/conformance/live"

  abort "conformance:live did not complete" unless Conformance::Live.new.run
rescue Conformance::Missing => e
  # Its message says what to set or fetch; any other error keeps its trace.
  abort e.message
end

desc "Write spec/fixtures/conformance/index.yml from the docs inventory's examples.json, after a DSPy bump reruns it"

task "conformance:index" do
  conformance
  require_relative "../spec/support/conformance/index"

  Conformance::Index.write
end
