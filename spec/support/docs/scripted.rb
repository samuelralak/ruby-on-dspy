# frozen_string_literal: true

module Docs
  # What a docs run puts in place of a real model: each LM[] the run's DummyLM, which caches nothing.
  module Scripted
    module_function

    def call(run)
      # LM[] built as the page writes it, so Ruby's checks run, then the run's DummyLM takes its place.
      RSpec::Mocks.allow_message(DSPyRb::LM, :[]).and_wrap_original do |original, model, *rest, **options|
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
