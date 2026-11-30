# frozen_string_literal: true

require "stringio"

module Docs
  # A docs example run as a reader runs it, offline: each model it names answers from the run's script, all of it.
  class Run
    extend Dry::Initializer

    param :file, DSPyRb::Wire::Types::Strict::String, reader: :private

    # Each model's answers as DSPyRb::DummyLM takes them: a list, or a map from text to answer.
    param :answers, DSPyRb::Wire::Types::Strict::Hash, reader: :private

    option :models, default: proc { {} }, reader: :private

    # The prompts the example's model calls send, which a text-keyed answer is found in; listeners may run at once.
    option :prompts, default: proc { Thread::Queue.new }, reader: :private

    EXAMPLES = File.join(Support::ROOT, "docs", "examples")

    # The examples under `folder` to run, by their paths in it: not the Helpdesk app's copies, its own tests' to prove.
    def self.examples(folder = EXAMPLES)
      Dir.glob("**/*.rb", base: folder).reject { _1.start_with?("helpdesk/") }
    end

    # What the example prints, once it has used every answer; the gem's settings and the keys are put back after it.
    def printed
      output = isolated { keyed { listened { captured { load(file, true) } } } }
      left = unused

      raise "#{file} leaves answers for #{left.join(" and ")} unused" if left.any?

      output
    end

    # The run's one DummyLM for a model, made from its answers as the example first names it.
    def lm(model)
      models[model] ||= DSPyRb::DummyLM[answers.fetch(model)]
    end

    private

    # A Python of the run's own, LM[] scripted, and the gem's settings as they were after it.
    def isolated
      saved = DSPyRb.config.to_h

      # A Python started before would keep its own settings, not those the example configures.
      DSPyRb::Runtime::Registry.shutdown

      scripted
      yield
    ensure
      DSPyRb::Runtime::Registry.shutdown(0)
      Support.configure(**saved)
    end

    # LM[] for the spec: built as the page writes it, so Ruby's checks run, then the run's DummyLM takes its place.
    def scripted
      RSpec::Mocks.allow_message(DSPyRb::LM, :[]).and_wrap_original do |original, model, *rest, **options|
        original.call(model, *rest, **options)
        lm(model)
      end
    end

    # The specs' made-up keys in the environment, where a reader's app keeps its real ones.
    def keyed
      saved = ENV.to_h.slice(*Support::KEYS.keys)

      ENV.update(Support::KEYS)
      yield
    ensure
      Support::KEYS.each_key { ENV.delete(_1) }

      ENV.update(saved)
    end

    def listened(&)
      DSPyRb.context(on_call: ->(call) { prompts << call.messages.map(&:text).join("\n") }, &)
    end

    def captured
      out = $stdout

      $stdout = StringIO.new
      yield
      $stdout.string
    ensure
      $stdout = out
    end

    # The models whose answers the example did not all use.
    def unused
      seen = Array.new(prompts.size) { prompts.pop }

      answers.keys.reject { used?(_1, seen) }
    end

    # Each of a list's answers given out, or each text-keyed answer's text in a prompt sent.
    def used?(model, seen)
      lm = models[model]
      given = answers.fetch(model)

      return false unless lm
      return lm.next_index.nil? if given.is_a?(::Array)

      given.each_key.all? { |text| seen.any? { _1.include?(text.to_s) } }
    end
  end
end
