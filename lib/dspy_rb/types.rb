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

    ANNOTATIONS = {
      ::String => "str",
      ::Integer => "int",
      ::Float => "float",
      Boolean => "bool"
    }.freeze

    class << self
      def annotation(type)
        ANNOTATIONS.fetch(type) { composite(type) }
      end

      private

      def composite(type)
        case type
        when List then "list[#{annotation(type.of)}]"
        when Dict then "dict[#{annotation(type.key)}, #{annotation(type.value)}]"
        when Optional then "Optional[#{annotation(type.of)}]"
        when Literal then "Literal[#{type.values.map { JSON.generate(_1) }.join(", ")}]"
        else
          raise ArgumentError,
                "a field's type is String, Integer, Float, Types::Boolean, or a List, Dict, Optional or Literal of " \
                "those, not #{type.inspect}"
        end
      end
    end
  end
end
