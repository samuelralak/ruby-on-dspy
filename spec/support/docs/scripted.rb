# frozen_string_literal: true

require_relative "jev"

module Docs
  # What a docs run puts in place of a real model: each LM[] the run's DummyLM, which caches nothing, or Jev's stand-in.
  module Scripted
    module_function

    # Each model's answers, Jev's given to its stand-in; `place` names the example.
    def call(run, answers, place)
      jev = answers.select { Jev.model?(_1) }

      Jev.script(jev, place) if jev.any?

      # LM[] built as the page writes it, so Ruby's checks run, then the run's DummyLM takes its place.
      RSpec::Mocks.allow_message(DSPyRb::LM, :[]).and_wrap_original do |original, model, *rest, **options|
        next original.call(model, *rest, **options, **Jev.stand_in) if Jev.model?(model)

        original.call(model, *rest, **options)
        run.lm(model)
      end

      # ReAnchor refuses a model whose cache is off; a page's model caches, so the page shows no require_cache: false.
      RSpec::Mocks.allow_message(DSPyRb::ReAnchor, :[]).and_wrap_original do |original, **options|
        original.call(**options, require_cache: false)
      end
    end
  end
end
