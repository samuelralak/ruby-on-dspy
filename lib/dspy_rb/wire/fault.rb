# frozen_string_literal: true

module DSPyRb
  module Wire
    # A line of Python's that breaks the wire: why, by where it departs and never by a value, the shape it claims, the
    # Ruby request it belongs to, and a callback's own id to answer it by.
    class Fault < Dry::Struct
      schema schema.strict

      TOP = "its top"

      attribute :reason, Types::Text
      attribute? :shape, Types::Strict::Class
      attribute? :request, Types::Id
      attribute? :callback, Types::Id

      class << self
        # Where `value` departs from `type`: a path of keys and indexes, or nil when it fits.
        def at(type, value, path = nil)
          return in_shape(type, value, path) if type.is_a?(::Class) && type < Shape
          return in_either(type, value, path) if type.is_a?(Dry::Types::Sum)
          return in_items(type.member, value, path) if type.respond_to?(:member) && value.is_a?(::Array)

          here(path) unless fits?(type, value)
        end

        private

        def in_shape(shape, value, path)
          return here(path) unless value.is_a?(::Hash)

          keys = shape.schema.keys
          unknown = value.keys - keys.map(&:name)

          return join(path, unknown.first) if unknown.any?

          keys.lazy.filter_map { in_key(_1, value, join(path, _1.name)) }.first
        end

        def in_key(key, value, path)
          return at(key.type, value[key.name], path) if value.key?(key.name)

          path if key.required? && !key.type.default?
        end

        # The form the value went furthest into is the one it meant.
        def in_either(sum, value, path)
          faults = [sum.left, sum.right].map { at(_1, value, path) }

          return if faults.include?(nil)

          deepest = faults.max_by(&:size)

          deepest.size > path.to_s.size ? deepest : here(path)
        end

        def in_items(type, items, path)
          items.each_with_index.lazy.filter_map { |item, index| at(type, item, "#{path}[#{index}]") }.first
        end

        def fits?(type, value)
          type.call(value)
          true
        rescue StandardError
          false
        end

        def here(path) = path || TOP

        def join(path, key) = [path, key].compact.join(".")
      end
    end
  end
end
