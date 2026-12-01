# frozen_string_literal: true

require "rbconfig"

module Support
  # Ruby processes of their own, each of which starts Python and says its pid before the body it is given.
  module Owners
    SCRIPT = [
      { match: "slow", fields: { answer: "late" }, delay: 30 },
      { match: "steady", fields: { answer: "in time" }, delay: 1.5 },
      { match: "long", fields: { answer: "x" * 100_000 } },
      { match: "Hamlet", fields: { answer: "Shakespeare" } }
    ].freeze

    PRELUDE = <<~RUBY
      require "dspy_rb"
      DSPyRb.configure do |config|
        config.lm = DSPyRb::LM["openai/gpt-4.1-mini", api_base: ENV.fetch("SPEC_API_BASE"), model_type: "chat",
                                                       cache: false, num_retries: 0]
        config.env = { "OPENAI_API_KEY" => "spec-openai-key" }
      end
      $stdout.puts(DSPyRb::Runtime::Registry.current.pid)
      $stdout.flush
    RUBY

    def self.included(group)
      group.before { script(*SCRIPT) }
    end

    def predictor
      DSPyRb::Predict["question -> answer"]
    end

    def spawn_owner(body)
      reader, writer = IO.pipe
      environment = { "RUBY_ON_DSPY_ENVIRONMENT" => Support::ENVIRONMENT, "SPEC_API_BASE" => "#{provider}/v1" }
      lib = File.join(Support::ROOT, "lib")
      pid = Process.spawn(environment, RbConfig.ruby, "-I", lib, "-e", "#{PRELUDE}#{body}", out: writer)

      writer.close
      [pid, Integer(Support.line(reader, 60))]
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
