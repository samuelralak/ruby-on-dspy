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

    ANNOTATIONS = {
      ::String => "str",
      ::Integer => "int",
      ::Float => "float",
      Boolean => "bool",
      History => "dspy.History"
    }.freeze

    class << self
      # The annotation of a type given at `place`, the declaration a refusal names.
      def annotation(type, place)
        ANNOTATIONS.fetch(type) { composite(type, place) }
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
          raise Error,
                "#{place} takes a type that is String, Integer, Float, Types::Boolean, Types::History, or a List, " \
                "Dict, Optional or Literal of those, not #{type.is_a?(::Module) ? type : Error.class_of(type)}"
        end
      end
    end
  end
end
