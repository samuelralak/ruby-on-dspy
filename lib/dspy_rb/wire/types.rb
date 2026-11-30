# frozen_string_literal: true

module DSPyRb
  module Wire
    # The wire's dry-types.
    module Types
      include Dry.Types(default: :strict)

      Text = Strict::String
      Name = Strict::String.constrained(min_size: 1)
      Id = Strict::Integer.constrained(gteq: 1)
      Count = Strict::Integer.constrained(gteq: 0)
      Number = Strict::Integer | Strict::Float
      Values = Strict::Hash.constructor { |hash| Json.values(hash) }

      # Any one value JSON carries, as a Ruby callback returns it.
      JsonValue = Any.constructor { |value| Json.value(value) }

      # A file Python writes or reads, named in full, since Python's working folder may not be Ruby's.
      Path = Strict::String.constructor { |path| path.is_a?(::String) ? File.expand_path(path) : path }
    end
  end
end
