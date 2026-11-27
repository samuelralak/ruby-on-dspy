# frozen_string_literal: true

module DSPyRb
  module Values
    # The types that name the gem's values, for each place that takes one.
    module Types
      # Examples, as demos and a devset are given.
      Examples = Wire::Types::Strict::Array.of(Wire::Types.Instance(Example))
    end
  end
end
