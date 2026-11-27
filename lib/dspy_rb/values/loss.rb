# frozen_string_literal: true

module DSPyRb
  module Values
    # Why a channel was lost: every request after it is refused with this.
    class Loss < Dry::Struct
      schema schema.strict

      attribute :reason, Wire::Types::Text
    end
  end
end
