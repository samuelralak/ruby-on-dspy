# frozen_string_literal: true

module DSPyRb
  module Wire
    # Where a value departs from a type of the wire or a struct of the gem's: a path of keys and indexes, never a value.
    module Departure
      TOP = "its top"

      class << self
        # Where `value` departs from `type`, or nil when it fits.
        def at(type, value, path = nil)
          return if fits?(type, value)
          return in_shape(keys(type), value, path) if keys(type)
          return in_either(type, value, path) if type.is_a?(Dry::Types::Sum)
          return in_items(type.member, value, path) if type.respond_to?(:member) && value.is_a?(::Array)

          here(path)
        end

        # `value` as `type` takes it; a refusal names `place` and where it departs, never the value.
        def taken(type, value, place)
          # A key that is no name has no path to name it by, so it is refused by its class first.
          Json.keyed(value, place) if keys(type) && value.is_a?(::Hash)

          # By `call`, since a struct's own `[]` may be the constructor that asks for this.
          type.call(value)
        rescue Dry::Types::CoercionError
          # No cause: the library's error quotes the value, and Ruby and error trackers print an error's causes.
          raise Error, refusal(type, value, place), cause: nil
        end

        private

        def refusal(type, value, place)
          path = at(type, value)

          return "#{place} cannot take the value given" if path.nil? || path == TOP
          return "#{place} cannot take #{path} as given" unless keys(type)

          "#{place} #{by_key(keys(type), value, path)}"
        end

        # What a Hash's refusal says of the first key where it departs.
        def by_key(keys, value, path)
          key = path[/\A[^.\[]+/].to_sym

          return "takes no #{key}" unless keys.map(&:name).include?(key)
          return "takes #{key} as a Symbol" if value.key?(key.to_s)
          return "needs #{key}" unless value.key?(key)

          "cannot take #{path} as given"
        end

        def struct?(type)
          type.is_a?(::Class) && type < Dry::Struct
        end

        # The named keys a Hash is checked by, a struct's or a schema's such as a setting's; nil for any other type.
        def keys(type)
          return type.schema.keys if struct?(type)

          type.keys if type.respond_to?(:keys)
        end

        def in_shape(keys, value, path)
          return here(path) unless value.is_a?(::Hash)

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

        def here(path)
          path || TOP
        end

        def join(path, key)
          [path, key].compact.join(".")
        end
      end
    end
  end
end
