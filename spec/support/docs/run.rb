# frozen_string_literal: true

require "stringio"
require "tmpdir"
require_relative "jev"
require_relative "priced"
require_relative "scripted"

module Docs
  # A docs example run as a reader runs it, offline: each model it names answers from the run's script, all of it.
  class Run
    extend Dry::Initializer

    TOKENS = DSPyRb::Wire::Types::Strict::Array.of(DSPyRb::Wire::Types::Strict::Integer)

    param :file, DSPyRb::Wire::Types::Strict::String, reader: :private

    # Each model's answers as DSPyRb::DummyLM takes them: a list, or a map from text to answer.
    param :answers, DSPyRb::Wire::Types::Strict::Hash, reader: :private

    # A run whose example reads its calls' records, such as their cost or model: each goes to the stand-in provider.
    option :priced, DSPyRb::Wire::Types::Strict::Bool, default: proc { false }, reader: :private

    # Each priced call's tokens as a real call used them, as Support.script takes them: for all, or for each answer.
    option :usage,
           (TOKENS | DSPyRb::Wire::Types::Strict::Array.of(TOKENS)).optional,
           default: proc {},
           reader: :private

    # An example whose DSPy prints progress no page shows, such as a compile's, run as a spec tagged :quiet runs.
    option :quiet, DSPyRb::Wire::Types::Strict::Bool, default: proc { false }, reader: :private

    # The examples it builds on, loaded before it, as an app's files use each other's classes.
    option :loads,
           DSPyRb::Wire::Types::Strict::Array.of(DSPyRb::Wire::Types::Strict::String),
           default: proc { [] },
           reader: :private

    option :models, default: proc { {} }, reader: :private

    # The prompts the example's model calls send, which a text-keyed answer is found in; listeners may run at once.
    option :prompts, default: proc { Thread::Queue.new }, reader: :private

    EXAMPLES = File.join(Support::ROOT, "docs", "examples")

    # The top-level object an example runs as, whose methods and instance variables the next example would see.
    MAIN = TOPLEVEL_BINDING.receiver

    # The examples under `folder` to run, by their paths in it: not the Helpdesk app's copies, nor a page's tests.
    def self.examples(folder = EXAMPLES)
      Dir.glob("**/*.rb", base: folder).reject { _1.start_with?("helpdesk/") || _1.end_with?("_test.rb") }
    end

    # What the example prints, once it has used every answer; the gem's settings and the keys are put back after it.
    def printed
      output = apart { isolated { keyed { listened { captured { loaded } } } } }
      left = priced ? unsent : unused

      raise "#{file} leaves answers for #{left.join(" and ")} unused" if left.any?

      output
    end

    # The run's one DummyLM for a model, made from its answers as the example first names it.
    def lm(model)
      models[model] ||= DSPyRb::DummyLM[answers.fetch(model)]
    end

    private

    # A Python of the run's own, LM[] scripted, unheard if quiet, and the gem's settings as they were after it.
    def isolated(&)
      saved = DSPyRb.config.to_h

      # A Python started before would keep its own settings, not those the example configures.
      DSPyRb::Runtime::Registry.shutdown

      priced ? Priced.call(answers, usage, file) : Scripted.call(self, answers, file)
      quiet ? Support.unheard(&) : yield
    ensure
      DSPyRb::Runtime::Registry.shutdown(0)
      Support.configure(**saved)
    end

    # A folder of the example's own, removed after it, where a file it writes lands as a reader's script writes one.
    def apart(&)
      Dir.mktmpdir("ruby-on-dspy-example-") { Dir.chdir(_1, &) }
    end

    # The example and what it builds on, at the top as an app's files are; raised when they leave a method or ivar.
    def loaded
      files = [*loads, file]
      held = MAIN.instance_variables

      files.each { load(_1) }

      left = [*methods_in(files), *(MAIN.instance_variables - held)]

      raise "#{file} leaves #{left.join(" and ")} at the top, where a later example would see it" if left.any?
    ensure
      cleared(files, held)
    end

    # The top-level methods `files` define.
    def methods_in(files)
      Object.private_instance_methods(false).select do |name|
        files.include?(Object.instance_method(name).source_location&.first)
      end
    end

    # What `files` define at the top removed, and each ivar main gained since `held`, so the next example sees none.
    def cleared(files, held)
      # Only theirs: a library a call loads, such as pp's, keeps its constants.
      defined = Object.constants.select { files.include?(Object.const_source_location(_1)&.first) }

      defined.each { Object.send(:remove_const, _1) }

      methods_in(files).each { Object.send(:remove_method, _1) }

      (MAIN.instance_variables - held).each { MAIN.remove_instance_variable(_1) }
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

    # A priced run's models, unless it sent as many calls as their answers script; more than that raises.
    def unsent
      sent = Support.recorded.size
      given = answers.values.sum(&:size)

      raise "#{file} sent #{sent} model calls; its answers script #{given}" if sent > given

      sent < given ? answers.keys : []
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

      return Jev.sent?(model, given) if Jev.model?(model)
      return false unless lm
      return lm.next_index.nil? if given.is_a?(::Array)

      given.each_key.all? { |text| seen.any? { _1.include?(text.to_s) } }
    end
  end
end
