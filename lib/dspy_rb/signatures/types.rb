# frozen_string_literal: true

module DSPyRb
  # The types a signature's fields may name, each as the Python annotation DSPy parses.
  module Types
    # True or false.
    module Boolean; end

    List = Values::List
    Dict = Values::Dict
    Optional = Values::Optional
    Literal = Values::Literal
    History = Values::History
    Image = DSPyRb::Image
    Audio = DSPyRb::Audio

    ANNOTATIONS = {
      ::String => "str",
      ::Integer => "int",
      ::Float => "float",
      Boolean => "bool",
      History => "dspy.History",
      Image => "dspy.Image",
      Audio => "dspy.Audio",
      File => "dspy.File"
    }.freeze

    # The types a field may name, as a refusal lists them.
    VOCABULARY = "String, Integer, Float, Types::Boolean, Types::History, Types::Image, Types::Audio, Types::File, " \
                 "or a List, Dict, Optional or Literal of those"

    class << self
      # The annotation of a type given at `place`, the declaration a refusal names.
      def annotation(type, place)
        ANNOTATIONS.fetch(type) { composite(type, place) }
      end

      # Whether `type` holds one of `kinds` at any depth, told by the type, never by its annotation's text.
      def holds?(type, kinds)
        case type
        when List, Optional then holds?(type.of, kinds)
        when Dict then holds?(type.key, kinds) || holds?(type.value, kinds)
        else kinds.any? { type.equal?(_1) }
        end
      end

      def refuse_media(type, place)
        return unless holds?(type, [Image, Audio, File])

        raise Error, "#{place} takes no Image, Audio or File, which DSPy would read from the model's text"
      end

      private

      def composite(type, place)
        case type
        when List then "list[#{annotation(type.of, place)}]"
        when Dict then "dict[#{annotation(type.key, place)}, #{annotation(type.value, place)}]"
        when Optional then "Optional[#{annotation(type.of, place)}]"
        when Literal then "Literal[#{type.values.map { JSON.generate(_1) }.join(", ")}]"
        else
          # A class by its name, as code names it; any other object by its class alone.
          given = type.is_a?(::Module) ? type : Error.class_of(type)

          raise Error, "#{place} takes a type that is #{VOCABULARY}, not #{given}"
        end
      end
    end
  end
end
