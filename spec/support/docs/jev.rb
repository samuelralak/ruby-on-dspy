# frozen_string_literal: true

require_relative "priced"

module Docs
  # Jev in a docs run: the page's own LM at the stand-in TypeSafe provider, as a DummyLM never builds Jev's request.
  module Jev
    module_function

    def model?(model)
      model.start_with?("typesafe:")
    end

    # Each Jev model's answers in its own fields, as the stand-in gives them; `place` names the example.
    def script(answers, place)
      Support.script(*answers.flat_map { |model, given| rules(model, given, place) })
    end

    # A list's answers each once, in order; a map's for every call whose request holds its text, as JSON writes it.
    def rules(model, given, place)
      return Priced.answered(model, given, place) if given.is_a?(::Array)

      given.map { |text, fields| { match: text.to_s, fields: } }
    end

    # Whether the example sent the stand-in every answer: as many calls as a list holds, or each text a map keys by.
    def sent?(model, given)
      bodies = Support.recorded.map { _1["body"] }

      return bodies.count { _1.include?(%("#{model.split(":", 2).last}")) } == given.size if given.is_a?(::Array)

      given.each_key.all? { |text| bodies.any? { _1.include?(text.to_s) } }
    end

    # Where a page's Jev goes: each call sent afresh, as DSPy's cache would answer a repeat of an earlier run's call.
    def stand_in
      { api_base: Support.provider, cache: false }
    end
  end
end
