# frozen_string_literal: true

module DSPyRb
  # DSPy's LM, which Python builds from its description and calls: DSPyRb::LM["openai/gpt-4.1-mini"].call("Hi").
  class LM
    extend Dry::Initializer

    # What Python builds it from: a model and DSPy's options.
    param :description, proc { |given, lm| described(given, lm.class) }

    # DSPy's options whole, the variable naming its key apart.
    def self.[](model, api_key_env: nil, **options)
      options = Wire::Json.values(options, to_s)

      new(Wire::Departure.taken(Wire::LM, { model:, options:, api_key_env: }.compact, to_s))
    end

    # The description `new` takes; anything else is its builders'.
    def self.described(given, made)
      return given if given.is_a?(Wire::LM)

      raise Error, "#{made}.new takes the description Python builds it from: make one with #{made}[model]"
    end

    private_class_method :described

    # DSPy's lm(prompt, **options): a candidate's each output, text or a Hash for DSPy's dict; options pass whole.
    def call(prompt, **options)
      Execution::Step.new.generate(self, prompt, options, place: "#{self.class}#call")
    end

    # DSPy's lm.copy(**options), made in Python from this LM by DSPy's own copy, its model and key kept.
    def copy(**options)
      options = Wire::Json.values(options, "#{self.class}#copy")

      self.class.new(description.new(copies: [*description.copies, options]))
    end

    # DSPy's lm.kwargs, frozen: each call's default options, a copy's included; never a key, key-like values hidden.
    def kwargs
      Execution::Step.new.kwargs(self)
    end
  end
end
