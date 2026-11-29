# frozen_string_literal: true

require "rspec/core/rake_task"
require "rubocop/rake_task"
require_relative "spec/support/support"

RSpec::Core::RakeTask.new(:spec)
RuboCop::RakeTask.new

PYTHON_CHECKS = [
  %w[pytest -q],
  %w[ruff check .],
  %w[ruff check --select COM812 .],
  %w[ruff format --check .],
  %w[mypy],
  %w[pyright],
  %w[
    python
    -m
    mypy.stubtest
    dspy
    litellm.litellm_core_utils.request_timeout_resolver
    tqdm
    --mypy-config-file
    stubtest.ini
    --ignore-missing-stub
    --allowlist
    stubtest_allowlist.txt
  ]
].freeze

desc "Run the Python side's tests, ruff, mypy, pyright and stubtest"

task :python do
  # DSPy's disk cache, which stubtest's import of DSPy opens, in a folder of the run's own; pytest names its own.
  Dir.mktmpdir("dspy-rb-checks-") do |cache|
    environment = {
      "UV_PYTHON_INSTALL_DIR" => File.join(Support::ENVIRONMENT, "python"),
      "UV_PYTHON_PREFERENCE" => "only-managed",
      "DSPY_CACHEDIR" => cache
    }

    # Compiled first, as setup compiles an environment, so no source is warned of as a check first imports it.
    sh(environment, "uv", "sync", "--locked", "--compile-bytecode", "--quiet", chdir: "python")

    PYTHON_CHECKS.each { sh(environment, "uv", "run", "--locked", *_1, chdir: "python") }
  end
end

desc "Build the specs' Python environment (Support::ENVIRONMENT), its data group included"

task :setup do
  require_relative "lib/dspy_rb"
  DSPyRb.config.environment = Support::ENVIRONMENT
  DSPyRb::Setup::Environment.setup(groups: ["data"])
end

task default: %i[spec rubocop python]
