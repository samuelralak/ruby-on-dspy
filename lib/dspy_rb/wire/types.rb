# frozen_string_literal: true

module DSPyRb
  module Wire
    # The wire's dry-types, and the check of what JSON can carry.
    module Types
      include Dry.Types(default: :strict)

      Text = Strict::String
      Name = Strict::String.constrained(min_size: 1)
      Id = Strict::Integer.constrained(gteq: 1)
      Count = Strict::Integer.constrained(gteq: 0)
      Number = Strict::Integer | Strict::Float
      Values = Strict::Hash.constructor { |hash| Types.values(hash) }

      # Any one value JSON carries, as a Ruby callback returns it.
      JsonValue = Any.constructor { |value| Types.json_value(value) }

      # A file Python writes or reads, named in full, since Python's working folder may not be Ruby's.
      Path = Strict::String.constructor { |path| path.is_a?(::String) ? File.expand_path(path) : path }

      class << self
        # Each value as JSON carries it, by its name; a refusal names `place`, the call it was given to, if any.
        def values(hash, place = nil)
          keyed(hash, place).to_h { |key, value| [key, json(value, place ? "#{place}'s #{key}" : key.to_s)] }
        end

        # A Hash's keys as Symbols, each refused, by its class alone, unless a String or a Symbol; anything but a Hash
        # refused by its class, naming `place` if any.
        def keyed(hash, place = nil)
          unless hash.is_a?(::Hash)
            refusal = place ? "#{place} takes values as" : "values come as"

            raise Error, "#{refusal} a Hash, not #{Error.class_of(hash)}"
          end

          hash.transform_keys do |key|
            next key.to_sym if key.is_a?(::String) || key.is_a?(::Symbol)

            refusal = place ? "#{place} takes a name as" : "a name is"

            raise Error, "#{refusal} a String or a Symbol, not #{Error.class_of(key)}"
          end
        end

        # A list of names as the wire carries them, a Symbol as its text; any other item stays as it was given, for the
        # wire to refuse where it departs, never sent as its to_s.
        def names(given)
          return given unless given.is_a?(::Array)

          given.map { _1.is_a?(::Symbol) ? _1.to_s : _1 }
        end

        # `value` as JSON carries it, a refusal naming where it departs from `path`, the place it was given at.
        def json_value(value, path = "value")
          json(value, path)
        end

        private

        def json(value, path)
          case value
          when ::Array then value.each_with_index.map { |item, index| json(item, "#{path}[#{index}]") }
          when ::Hash then value.to_h { |key, item| [key.to_s, json(item, "#{path}.#{key}")] }
          else scalar(value, path)
          end
        end

        def scalar(value, path)
          case value
          when ::String then utf8(value, path)
          when ::Integer, true, false, nil then value
          when ::Float then value.finite? ? value : raise(Error, "#{path} is #{value}, which JSON cannot carry")
          else raise Error, "#{path} is #{Error.class_of(value)}, which JSON cannot carry"
          end
        end

        def utf8(string, path)
          return string if [Encoding::UTF_8, Encoding::US_ASCII].include?(string.encoding) && string.valid_encoding?

          raise Error, "#{path} is not text in UTF-8 (#{string.encoding})"
        end
      end
    end
  end
end
