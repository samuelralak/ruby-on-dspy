# frozen_string_literal: true

module DSPyRb
  module Wire
    # Every struct's base, a message's and a value's: keys strict, and hashed anew in each process.
    class Structure < Dry::Struct
      schema schema.strict

      # A struct declared in an attribute's block takes this base too.
      abstract

      # Its hash worked out on each call, since Dry::Struct keeps one that Marshal and YAML carry to another process.
      include Dry::Equalizer(:__attributes__, inspect: false)
    end
  end
end
