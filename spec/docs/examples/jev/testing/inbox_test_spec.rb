# frozen_string_literal: true

require "open3"
require "rbconfig"

RSpec.describe "docs/examples/jev/testing/inbox_test.rb" do
  it "passes its five tests, run as its page runs it, beside the inbox" do
    examples = File.join(Support::ROOT, "docs", "examples", "jev")
    test = File.join(examples, "testing", "inbox_test.rb")
    inbox = File.join(examples, "scores", "inbox.rb")
    environment = { "RUBY_ON_DSPY_ENVIRONMENT" => Support::ENVIRONMENT }
    output, status = Open3.capture2e(environment, RbConfig.ruby, "-r", "ruby-on-dspy", "-r", inbox, test)

    expect([status.success?, output[/^\d+ runs.*/]])
      .to eq([true, "5 runs, 5 assertions, 0 failures, 0 errors, 0 skips"])
  end
end
