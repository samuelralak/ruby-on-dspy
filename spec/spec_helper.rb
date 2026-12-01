# frozen_string_literal: true

require "dspy_rb"
require "io/wait"
require "tmpdir"

# The helpers every suite shares, and the stand-in hosts; each comparison loads its own.
Dir[File.join(__dir__, "support", "{,hosts/}*.rb")].each { require _1 }

DSPyRb.config.environment = Support::ENVIRONMENT

# The run prints only the checkers' own output; a spec about a logged line turns DSPy's logs on and reads them.
DSPyRb.config.logging = false

RSpec::Matchers.define_negated_matcher(:exclude, :include)

# DSPy's disk cache, which each `import dspy` opens (dspy/utils/caching.py:5-16), in the run's own folder.
ENV["DSPY_CACHEDIR"] = File.join(Support::CACHES, "dspy")

# The run's own caches, removed by the process that made them, not a forked child.
owner = Process.pid

at_exit { FileUtils.rm_rf(Support::CACHES) if Process.pid == owner }

RSpec.configure do |config|
  config.disable_monkey_patching!

  config.expect_with(:rspec) { _1.syntax = :expect }

  config.include(Support)

  config.around(:each, :python) { |example| Support.fresh_python(lm: Support.openai, &example) }

  # One Python for a whole group, whose examples leave it as they found it.
  config.before(:context, :one_python) { @replaced = Support.start_python(lm: Support.openai) }

  config.after(:context, :one_python) { Support.stop_python(@replaced) }

  # A compile prints DSPy's lines, which the run must not show; runtime/child_spec.rb reads one.
  config.before(:each, :quiet) { Support.started_unheard }
end
