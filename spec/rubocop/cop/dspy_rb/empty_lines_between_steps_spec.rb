# frozen_string_literal: true

require "rubocop"
require "rubocop/rspec/support"
require_relative "../../../../rubocop/cop/dspy_rb/empty_lines_between_steps"

RSpec.describe RuboCop::Cop::DSPyRb::EmptyLinesBetweenSteps, "around a control statement", :config do
  it "wants an empty line before and after a multi-line one" do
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
end

RSpec.describe RuboCop::Cop::DSPyRb::EmptyLinesBetweenSteps, "around a call with a block", :config do
  it "counts one, on one line or many, as a block statement" do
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
end

RSpec.describe RuboCop::Cop::DSPyRb::EmptyLinesBetweenSteps, "after local assignments", :config do
  it "wants an empty line after a group of them, which stay together" do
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
end

RSpec.describe RuboCop::Cop::DSPyRb::EmptyLinesBetweenSteps, "beside a comment", :config do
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
end

RSpec.describe RuboCop::Cop::DSPyRb::EmptyLinesBetweenSteps, "after a heredoc", :config do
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
end

RSpec.describe RuboCop::Cop::DSPyRb::EmptyLinesBetweenSteps, "on spaced steps", :config do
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

RSpec.describe RuboCop::Cop::DSPyRb::EmptyLinesBetweenSteps, "above a commented statement", :config do
  it "sets each commented declaration apart, and keeps uncommented ones together" do
    expect_offense(<<~RUBY)
      class Child
        param :pid, Integer
        param :name, String
        # How long it is given to end on its own.
        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Add an empty line above this statement's comment.
        option :stop_wait, default: proc { 5 }
        # A forked worker never stops its parent's Python.
        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Add an empty line above this statement's comment.
        option :owner, default: proc { 2 }
      end
    RUBY

    expect_correction(<<~RUBY)
      class Child
        param :pid, Integer
        param :name, String

        # How long it is given to end on its own.
        option :stop_wait, default: proc { 5 }

        # A forked worker never stops its parent's Python.
        option :owner, default: proc { 2 }
      end
    RUBY
  end
end

RSpec.describe RuboCop::Cop::DSPyRb::EmptyLinesBetweenSteps, "beside a comment heading a group", :config do
  it "leaves the group together, and a commented first statement as it is" do
    expect_no_offenses(<<~RUBY)
      module Uv
        # The release pinned, and where it is fetched from.
        RELEASE = "0.9.5"
        RELEASES = "https://example.com"

        def fetch
          # Both ends block, so a long line comes whole.
          requests.nonblock = false
          replies.nonblock = false
        end
      end
    RUBY
  end
end

RSpec.describe RuboCop::Cop::DSPyRb::EmptyLinesBetweenSteps, "above a commented step", :config do
  it "sets a commented step in a method's body apart too" do
    expect_offense(<<~RUBY)
      def spawned
        child = spawn
        # Ended in the background, so the caller learns at once.
        ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Add an empty line above this statement's comment.
        on_loss = -> { finish(child) }

        greeted(on_loss)
      end
    RUBY

    expect_correction(<<~RUBY)
      def spawned
        child = spawn

        # Ended in the background, so the caller learns at once.
        on_loss = -> { finish(child) }

        greeted(on_loss)
      end
    RUBY
  end
end
