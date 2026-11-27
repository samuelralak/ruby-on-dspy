# frozen_string_literal: true

require "rubocop"
require "rubocop/rspec/support"
require_relative "../../../../rubocop/cop/dspy_rb/empty_lines_between_steps"

RSpec.describe RuboCop::Cop::DSPyRb::EmptyLinesBetweenSteps, :config do
  include RuboCop::RSpec::ExpectOffense

  it "wants an empty line before and after a multi-line control statement" do
    expect_offense(<<~RUBY)
      def run
        prepare
        if ready?
        ^^^^^^^^^ Add an empty line before this block statement.
          go
        end
        ^^^ Add an empty line after this block statement.
        finish
      end
    RUBY

    expect_correction(<<~RUBY)
      def run
        prepare

        if ready?
          go
        end

        finish
      end
    RUBY
  end

  it "counts a call with a block, one line or many, as a block statement" do
    expect_offense(<<~RUBY)
      def run
        prepare
        items.each { _1.call }
        ^^^^^^^^^^^^^^^^^^^^^^ Add an empty line before this block statement.
      end
    RUBY

    expect_correction(<<~RUBY)
      def run
        prepare

        items.each { _1.call }
      end
    RUBY
  end

  it "wants an empty line after a group of local assignments, which stay together" do
    expect_offense(<<~RUBY)
      def run
        first = 1
        second, third = pair
        ^^^^^^^^^^^^^^^^^^^^ Add an empty line after these assignments.
        use(first, second, third)
      end
    RUBY

    expect_correction(<<~RUBY)
      def run
        first = 1
        second, third = pair

        use(first, second, third)
      end
    RUBY
  end

  it "puts the empty line above a comment that goes with the next statement" do
    expect_offense(<<~RUBY)
      def run
        prepare
        # Why it loops.
        loop do
        ^^^^^^^ Add an empty line before this block statement.
          work
        end
      end
    RUBY

    expect_correction(<<~RUBY)
      def run
        prepare

        # Why it loops.
        loop do
          work
        end
      end
    RUBY
  end

  it "ends a statement at the end of its heredoc" do
    expect_offense(<<~RUBY)
      def run
        text = <<~TEXT
          body
        TEXT
        lines.each { puts text }
        ^^^^^^^^^^^^^^^^^^^^^^^^ Add an empty line before this block statement.
      end
    RUBY

    expect_correction(<<~RUBY)
      def run
        text = <<~TEXT
          body
        TEXT

        lines.each { puts text }
      end
    RUBY
  end

  it "leaves spaced steps, one-line assignments with a block, and modifier conditions" do
    expect_no_offenses(<<~RUBY)
      def run
        items.each { _1.call }

        values = items.map { _1 * 2 }
        count = values.size

        log(count) if count.positive?
        deliver(values)
        [values, count]
      end
    RUBY
  end
end
