# frozen_string_literal: true

module DSPyRb
  # A model and DSPy's open option set, as DSPyRb::LM["openai/gpt-4.1-mini", temperature: 1.0].
  class LM < Dry::Struct
    # No key travels in a request: Python reads it from its own environment.
    REFUSED = "api_key: is refused: set the key in DSPyRb.config.env, under the provider's own variable or the one " \
              "api_key_env: names"

    Options = Wire::Types::Values.constructor { |options| options.key?(:api_key) ? raise(Error, REFUSED) : options }

    schema schema.strict

    attribute :model, Wire::Types::Name
    attribute :options, Options
    attribute? :api_key_env, Wire::Types::Name

    def self.[](model, api_key_env: nil, **options) = new({ model:, options:, api_key_env: }.compact)

    def self.host(name) = Wire::HostLM.new(host: name.to_s)

    def description = Wire::LM.new(to_h)
  end
end
