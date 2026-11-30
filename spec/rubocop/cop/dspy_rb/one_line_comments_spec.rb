# frozen_string_literal: true

require "rubocop"
require "rubocop/rspec/support"
require_relative "../../../../rubocop/cop/dspy_rb/one_line_comments"

RSpec.describe RuboCop::Cop::DSPyRb::OneLineComments, :config do
  it "flags each line a comment runs onto" do
    expect_offense(<<~RUBY)
      # Why it waits, which takes
      # more words than one line holds,
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Keep a comment to one short line, or let the code say it.
      # and more.
      ^^^^^^^^^^^ Keep a comment to one short line, or let the code say it.
      wait
    RUBY
  end

  it "leaves one-line comments, apart or beside code, and the magic ones" do
    expect_no_offenses(<<~RUBY)
      #!/usr/bin/env ruby
      # frozen_string_literal: true

      # Why it waits.
      wait # until it is ready
      # Why it goes.
      go

      # Why it ends.
      finish
    RUBY
  end
end
