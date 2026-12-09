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

      # A field's or argument's name; DSPy imports a name it can't resolve (dspy/signatures/signature.py:717-736).
      Identifier = Strict::String.constrained(format: /\A[A-Za-z_][A-Za-z0-9_]*\z/)

      # A Ruby class's name, as code writes it.
      Constant = Strict::String.constrained(format: /\A[A-Z]\w*(?:::[A-Z]\w*)*\z/)

      # A declared type's name in a field's annotation, as the gem writes it, bound to that type in Python.
      Placeholder = Strict::String.constrained(format: /\ADecision_[0-9a-f]{64}\z/)

      # Any one value JSON carries, as a Ruby callback returns it.
      JsonValue = Any.constructor { |value| Json.value(value) }

      # A file or folder Python uses, named in full, since Python's working folder may not be Ruby's; "" names none.
      Path = Name.constructor { |path| File.expand_path(path) unless File.path(path).empty? }
    end
  end
end
