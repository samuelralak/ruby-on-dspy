# frozen_string_literal: true

# The conformance suite: DSPy's own docs examples, each beside its Ruby translation, run alike on the stand-in provider.
module Conformance
  Types = Dry.Types(default: :strict)

  # A docs block both sides replace alike, never a line edited inside one: Python's code, and why it stands in. Ruby's
  # is the translation's own method for the block, since Ruby code in a string would need eval.
  class Swap < Dry::Struct
    schema schema.strict

    attribute :block, Types::String
    attribute :python, Types::String
    attribute :because, Types::String
  end

  # What a fragment leaves undefined, given before its first block: Python's code, and why. The translation gives its
  # own.
  class Given < Dry::Struct
    schema schema.strict

    attribute :python, Types::String
    attribute :because, Types::String
  end

  # One docs example: DSPy's own code beside its Ruby translation, run alike on the stand-in provider.
  class Case < Dry::Struct
    schema schema.strict

    # Its id in the docs inventory, which names its blocks in python/tests/fixtures/conformance/docs/.
    attribute :example, Types::String

    # Its page's translation: one method for each docs block, block10 for #10, and one for each outcome.
    attribute :translation, Types::Class
    attribute :script, Types::Array.of(Types::Hash).default([].freeze)
    attribute :outcomes, Types::Array.of(Types::String)

    # The URL of each file it reads, which conformance:fetch downloads once.
    attribute :data, Types::Array.of(Types::String).default([].freeze)
    attribute? :given, Given
    attribute :swaps, Types::Array.of(Swap).default([].freeze)

    # The error's class each of its blocks raises by the block's id: DSPy's docs code raises it on the stand-in too, so
    # conformance:live passes it and no other.
    attribute :raises, Types::Hash.map(Types::String, Types::String).default({}.freeze)

    # It makes model calls at once, on threads, which arrive in any order, so its requests are compared sorted.
    attribute :concurrent, Types::Bool.default(false)

    # It makes model calls, so conformance:live runs its Ruby side on each provider.
    attribute :live, Types::Bool.default(false)

    def name
      example
    end
  end
end
