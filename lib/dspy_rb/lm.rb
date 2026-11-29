# frozen_string_literal: true

module DSPyRb
  # DSPy's LM, which Python builds from its description and calls: DSPyRb::LM["openai/gpt-4.1-mini"].call("Hi").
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

    # DSPy's lm(prompt, **options): its list of outputs, a candidate's each, as text or as a Hash where DSPy gives a
    # dict. The options pass whole, cache: and rollout_id: among them.
    def call(prompt, **options)
      place = "#{self.class.name}#call"

      raise Error, "#{place} takes a prompt of text, not #{Error.class_of(prompt)}" unless prompt.is_a?(::String)

      prompt = Wire::Types.json_value(prompt, "#{place}'s prompt")

      Execution::Step.new.generate(description, prompt, Wire::Departure.taken(Wire::LM::Options, options, place))
    end
  end
end
