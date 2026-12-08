# frozen_string_literal: true

module DSPyRb
  module Values
    # One of doctor's checks.
    class Check < Wire::Structure
      attribute :name, Wire::Types::Name
      attribute :passed, Wire::Types::Strict::Bool
      attribute :detail, Wire::Types::Text
    end
  end
end
