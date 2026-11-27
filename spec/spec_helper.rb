# frozen_string_literal: true

require "dspy_rb"
require "io/wait"
require "tmpdir"

Dir[File.join(__dir__, "support", "*.rb")].each { require _1 }

DSPyRb.config.environment = Support::ENVIRONMENT

RSpec::Matchers.define_negated_matcher(:exclude, :include)

RSpec.configure do |config|
  config.disable_monkey_patching!

  config.expect_with(:rspec) { _1.syntax = :expect }

  config.include(Support)

  config.around(:each, :python) { |example| Support.fresh_python(lm: Support.openai, &example) }
end
