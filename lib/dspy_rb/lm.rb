# frozen_string_literal: true

module DSPyRb
  # DSPy's LM, which Python builds from its description: DSPyRb::LM["openai/gpt-4.1-mini", temperature: 1.0].
  class LM
    extend Dry::Initializer

    # What Python builds it from: a model with DSPy's open option set, or a host's own LM by its name; a refusal names
    # the class being made.
    param :description, proc { |given, lm| described(given, lm.class) }

    # DSPy's options whole, the variable naming its key apart.
    def self.[](model, api_key_env: nil, **options)
      new(Wire::Departure.taken(Wire::LM, { model:, options:, api_key_env: }.compact, name))
    end

    # A host's own LM, by the name it serves it under.
    def self.host(served)
      new(Wire::Departure.taken(Wire::HostLM, { host: served.to_s }, "#{name}.host"))
    end

    # The description `new` takes; anything else is its builders'.
    def self.described(given, made)
      return given if given.is_a?(Wire::LM) || given.is_a?(Wire::HostLM)

      builders = "#{made.name}[model] or #{made.name}.host(name)"

      raise Error, "#{made.name}.new takes the description Python builds it from: make one with #{builders}"
    end

    private_class_method :described
  end
end
