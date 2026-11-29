# frozen_string_literal: true

require_relative "python_views"

module DSPyRb
  module Wire
    # The wire's structs as data, and the two files written from it for Python.
    module Manifest
      ROOT = File.expand_path("../../python/dspy_rb/wire", __dir__)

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
        excludes?: "excludes"
      }.freeze

      # What both sides hold alike, written for Python as its constants.
      CONSTANTS = {
        "protocol" => PROTOCOL,
        "package" => VERSION,
        "requests_fd" => REQUESTS_FD,
        "replies_fd" => REPLIES_FD,
        "attach" => ATTACH,
        "key_like" => Secrets::KEY_LIKE.source
      }.freeze

      # The unions Python's code names, beside the two its reader reads by.
      GROUPS = { "Request" => REQUESTS, "Reply" => REPLIES, "Callback" => CALLBACKS, "Pooled" => POOLED }.freeze

      class << self
        def files
          data = to_h

          {
            File.join(ROOT, "wire.json") => "#{JSON.pretty_generate(data)}\n",
            File.join(ROOT, "shapes.py") => PythonViews.render(data)
          }
        end

        def write
          files.each { |path, content| File.write(path, content) }
        end

        def stale
          files.reject { |path, content| File.exist?(path) && File.read(path) == content }.keys
        end

        def to_h
          {
            **CONSTANTS,
            "from_ruby" => tagged(FROM_RUBY),
            "from_python" => tagged(FROM_PYTHON),
            "groups" => GROUPS.transform_values { |group| group.map { name(_1) } },
            "shapes" => shapes.to_h { [name(_1), keys(_1)] }
          }
        end

        private

        def shapes
          found = []
          pending = [*FROM_RUBY, *FROM_PYTHON]

          until pending.empty?
            shape = pending.shift

            next if found.include?(shape)

            found << shape
            pending.concat(shape.schema.keys.flat_map { held(_1.type) })
          end

          found.sort_by { name(_1) }
        end

        def held(type)
          if type.is_a?(::Class) && type < Shape then [type]
          elsif type.is_a?(Dry::Types::Sum) then held(type.left) + held(type.right)
          elsif type.respond_to?(:member) then held(type.member)
          else []
          end
        end

        def tagged(shapes)
          { "type" => "tagged", "tag" => "kind", "shapes" => shapes.to_h { [_1.kind, name(_1)] } }
        end

        def keys(shape)
          shape.schema.keys.to_h do |key|
            rule = { "required" => key.required?, "value" => descriptor(key.type) }

            rule["default"] = default(key.type) if key.type.default?
            [key.name.to_s, rule]
          end
        end

        def default(type)
          (type.is_a?(Dry::Types::Enum) ? type.type : type).value
        end

        def descriptor(type)
          if type.is_a?(::Class) && type < Shape then { "type" => "shape", "name" => name(type) }
          elsif type.is_a?(Dry::Types::Enum) then { "type" => "enum", "values" => type.values }
          elsif type.is_a?(Dry::Types::Sum) then union(type)
          elsif type.primitive == ::Array then { "type" => "array", "items" => descriptor(type.member) }
          else primitive(type)
          end
        end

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

        def json(argument)
          argument.is_a?(::Symbol) ? argument.to_s : argument
        end

        def union(type)
          forms = [descriptor(type.left), descriptor(type.right)].uniq

          forms.one? ? forms.first : { "type" => "union", "of" => forms }
        end

        def name(shape)
          shape.name.split("::").last
        end
      end
    end
  end
end
