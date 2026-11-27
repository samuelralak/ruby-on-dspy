# frozen_string_literal: true

module DSPyRb
  module Values
    # One of doctor's checks.
    class Check < Dry::Struct
      schema schema.strict

      attribute :name, Wire::Types::Name
      attribute :passed, Wire::Types::Strict::Bool
      attribute :detail, Wire::Types::Text
    end
  end
end
