# frozen_string_literal: true

module DSPyRb
  module Wire
    # A struct key's type as wire.json describes it, which Python's reader checks each value by.
    module Descriptor
      PRIMITIVES = {
        ::String => "string",
        ::Integer => "integer",
        ::Float => "number",
        ::TrueClass => "boolean",
        ::FalseClass => "boolean",
        ::Hash => "values",
        # Types::JsonValue: any one value JSON carries.
        ::Object => "value"
      }.freeze

      # dry-logic's predicates Python's reader checks, by the names wire.json gives them.
      CONSTRAINTS = {
        min_size?: "min_size",
        gteq?: "gteq",
        excludes?: "excludes",
        format?: "format"
      }.freeze

      class << self
        def of(type)
          if type.is_a?(::Class) && type < Shape then { "type" => "shape", "name" => named(type) }
          elsif type.is_a?(Dry::Types::Enum) then { "type" => "enum", "values" => type.values }
          elsif type.is_a?(Dry::Types::Sum) then union(type)
          elsif type.primitive == ::Array then { "type" => "array", "items" => of(type.member) }
          elsif type.is_a?(Dry::Types::Map) then keyed(type)
          else primitive(type)
          end
        end

        # A shape by its struct's own name, as wire.json names it everywhere.
        def named(shape)
          shape.name.split("::").last
        end

        private

        def primitive(type)
          rules = type.respond_to?(:rule) ? predicates(type.rule.to_ast) : {}

          { "type" => PRIMITIVES.fetch(type.primitive), "constraints" => rules.compact }.reject { _2 == {} }
        end

        # Each predicate's name and first argument; the type check itself is the descriptor's type.
        def predicates(ast)
          case ast
          in [:and, rules] then rules.map { predicates(_1) }.reduce(:merge)
          in [:predicate, [:type?, _]] then {}
          in [:predicate, [name, [[_, argument], *]]] then { CONSTRAINTS.fetch(name) => json(argument) }
          end
        end

        # A pattern as Python's re.fullmatch reads it, which anchors it whole.
        def json(argument)
          return argument.source.delete_prefix("\\A").delete_suffix("\\z") if argument.is_a?(::Regexp)

          argument.is_a?(::Symbol) ? argument.to_s : argument
        end

        # A Hash of one key type and one value type, each checked as Ruby's map checks it.
        def keyed(type)
          { "type" => "map", "keys" => of(type.key_type), "values" => of(type.value_type) }
        end

        # A union's forms in one list, a nested union's spliced in, each once.
        def union(type)
          forms = [type.left, type.right].map { of(_1) }.flat_map { _1["type"] == "union" ? _1["of"] : [_1] }.uniq

          forms.one? ? forms.first : { "type" => "union", "of" => forms }
        end
      end
    end
  end
end
