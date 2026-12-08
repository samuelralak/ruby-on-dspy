# frozen_string_literal: true

module Docs
  # What a priced docs run puts in place of a real model: each LM[] the page's own, sent to the stand-in provider.
  module Priced
    module_function

    # Each model's answers given in order, at the tokens each call reports; `place` names the example.
    def call(answers, usage, place)
      Support.script(*rules(answers, usage, place))

      RSpec::Mocks.allow_message(DSPyRb::LM, :[]).and_wrap_original do |original, model, *rest, **options|
        answers.fetch(model)

        original.call(model, *rest, **options, **stand_in)
      end
    end

    # Each answer once, in order, to its model's calls, each at its tokens where the fixture gives each answer's.
    def rules(answers, usage, place)
      given = answers.flat_map { |model, list| answered(model, list, place) }
      per_answer = usage&.first.is_a?(::Array)

      given.each_with_index.map { |rule, index| { **rule, usage: per_answer ? usage.fetch(index) : usage }.compact }
    end

    # A request names its model without the provider; an answer of text is the reply as the model wrote it.
    def answered(model, list, place)
      raise "#{place}'s priced answers are a list of answers, in order" unless list.is_a?(::Array)

      named = %("#{model.split(%r{[/:]}, 2).last}")

      list.map { { match: named, once: true, **(_1.is_a?(::String) ? { text: _1 } : { fields: _1 }) } }
    end

    # Where a priced run's calls go, each sent afresh: DSPy's cache would answer a repeat of an earlier run's call.
    def stand_in
      { api_base: "#{Support.provider}/v1", cache: false }
    end
  end
end
