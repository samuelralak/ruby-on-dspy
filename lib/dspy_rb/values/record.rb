# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's pydantic model declared in Ruby: each field typed as a signature's, each value checked as pydantic does.
    class Record < Model
      named_in "DSPyRb::Types"

      # A Float field's value, an Integer widened, as pydantic widens it.
      FLOAT = Wire::Types::Strict::Float.constructor { _1.is_a?(::Integer) ? _1.to_f : _1 }

      # A field's name, none pydantic reserves (pydantic/_internal/_fields.py:109-150, 335).
      NAME = /\A(?!model_(?:dump|validate)|model_config\z)[A-Za-z]\w*\z/

      # Module's own readers, so each scope is read as Ruby reads a constant.
      LOOKUP = %i[=== const_defined? autoload? const_get <].to_h { [_1, ::Module.instance_method(_1)] }.freeze

      # Each record class's name, so a mark naming one a code reload has unloaded loads it again, as a reference would.
      CLASS_NAMES = Set.new

      class << self
        def inherited(subclass)
          super
          CLASS_NAMES << subclass.name if subclass.name
        end

        # A field of a signature's type, kept as declared; a default makes it optional, anew each time as pydantic's.
        def field(name, type, desc: nil, default: Undefined)
          place = "#{self}.field"
          required = Undefined.equal?(default)

          unless name.to_s.match?(NAME)
            raise Error,
                  "#{place} takes no field named #{name}: start with a letter, use letters, digits, _, no pydantic name"
          end

          Types.shown({ name => nil }, self, "a field", remedy: "name it otherwise in #{place}")
          declared = RecordField.new(name: name.to_s, type:, desc:, required:, default: (default unless required))
          held = Wire::Types::Any.meta(field: declared.freeze).constructor(checked(type))

          attribute(name.to_sym, required ? held : held.default { held[declared.default] })
        end

        # Each field as declared, in order.
        def fields
          schema.keys.map { _1.type.meta.fetch(:field) }
        end

        # A record class by the name a mark gives it: the constant loaded under it, or, for a record's name, loaded now.
        def class_named(name)
          found = name.to_s.split("::").reduce(Object) do |scope, part|
            loaded?(scope, part, CLASS_NAMES.include?(name)) ? LOOKUP[:const_get].bind_call(scope, part, false) : break
          end

          return found if LOOKUP[:===].bind_call(::Class, found) && LOOKUP[:<].bind_call(found, self)

          raise Error, "a record's class is gone, or is no longer a record: build the predictor again"
        end

        # `value` with each record as its fields' Hash, through Arrays and plain Hashes, as DSPy's toDict dumps a model.
        def dumped(value)
          return Types.frozen(value.to_h) if value.is_a?(Record)
          return value.map { dumped(_1) }.freeze if value.is_a?(::Array)

          value.instance_of?(::Hash) ? value.transform_values { dumped(_1) }.freeze : value
        end

        private

        # Whether `scope` holds a constant named `part` already, or one to load now when `known`.
        def loaded?(scope, part, known)
          LOOKUP[:===].bind_call(::Module, scope) && LOOKUP[:const_defined?].bind_call(scope, part, false) &&
            (known || !LOOKUP[:autoload?].bind_call(scope, part, false))
        end

        # The dry-type a field's values take: a Hash made its record, a Dict's keys as JSON writes them.
        def checked(type)
          case type
          when List then Wire::Types::Strict::Array.of(checked(type.of))
          when Dict then Wire::Types::Strict::Hash.map(Wire::Types::Coercible::String, checked(type.value))
          when Optional then checked(type.of).optional
          when Literal then Wire::Types::Any.constrained(included_in: type.values)
          when Record.singleton_class then type
          else type.equal?(::Float) ? FLOAT : Wire::Types::Any.constrained(case: type)
          end
        end
      end
    end
  end
end
