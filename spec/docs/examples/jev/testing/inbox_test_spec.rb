# frozen_string_literal: true

require "open3"
require "rbconfig"

RSpec.describe "docs/examples/jev/testing/inbox_test.rb" do
  it "passes its seven tests, run as its page runs it, beside the inbox, with no real key in reach" do
    examples = File.join(Support::ROOT, "docs", "examples", "jev")
    test = File.join(examples, "testing", "inbox_test.rb")
    inbox = File.join(examples, "scores", "inbox.rb")
    environment = { "RUBY_ON_DSPY_ENVIRONMENT" => Support::ENVIRONMENT, **Support::KEYS }
    output, status = Open3.capture2e(environment, RbConfig.ruby, "-r", "ruby-on-dspy", "-r", inbox, test)

    expect([status.success?, output[/^\d+ runs.*/]])
      .to eq([true, "7 runs, 8 assertions, 0 failures, 0 errors, 0 skips"])
  end
end
