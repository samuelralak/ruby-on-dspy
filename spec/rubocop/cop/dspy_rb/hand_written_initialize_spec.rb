# frozen_string_literal: true

require "rubocop"
require "rubocop/rspec/support"
require_relative "../../../../rubocop/cop/dspy_rb/hand_written_initialize"

RSpec.describe RuboCop::Cop::DSPyRb::HandWrittenInitialize, "where it flags", :config do
  it "flags an initialize in a class that extends Dry::Initializer, wherever it is" do
    expect_offense(<<~RUBY, "/gem/spec/collector.rb")
      class Collector
        extend Dry::Initializer

        def initialize(...)
        ^^^^^^^^^^^^^^^^^^^ Do not write `initialize` in a class that extends Dry::Initializer: declare state as `param` or `option` defaults, and derive values with methods.
          super
          @calls = []
        end
      end
    RUBY
  end

  it "flags an initialize in lib/ outside an exception class" do
    expect_offense(<<~RUBY, "/gem/lib/dspy_rb/thing.rb")
      class Thing
        def initialize(name)
        ^^^^^^^^^^^^^^^^^^^^ Do not write `initialize` outside an exception class: use Dry::Initializer's `param` and `option` defaults, a method, or a Dry::Struct.
          @name = name
        end
      end
    RUBY
  end
end

RSpec.describe RuboCop::Cop::DSPyRb::HandWrittenInitialize, "where it leaves one", :config do
  it "leaves an exception class's initialize, which sets Ruby's message" do
    expect_no_offenses(<<~RUBY, "/gem/lib/dspy_rb/errors.rb")
      class Stopped < Error
        def initialize(stop)
          super("stopped: \#{stop}")
        end
      end
    RUBY
  end

  it "leaves classes outside lib/ that do not use Dry::Initializer" do
    expect_no_offenses(<<~RUBY, "/gem/spec/support/hosts/host.rb")
      class Host
        def initialize(&answer)
          @answer = answer
        end
      end
    RUBY
  end
end
