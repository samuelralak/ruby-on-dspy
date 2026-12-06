# frozen_string_literal: true

module DSPyRb
  module Wire
    # What JSON can carry, each value refused naming where it departs, never quoting it.
    module Json
      # The Arrays and Hashes a value may sit in: JSON's limit of 100 (generator.c:790), less the wire's own around it.
      DEPTH = 90

      class << self
        # Each value as JSON carries it, by its name; a refusal names `place`, the call it was given to, if any.
        def values(hash, place = nil)
          valued = keyed(hash, place).to_h { |key, item| [key, value(item, place ? "#{place}'s #{key}" : key.to_s)] }

          once(valued, hash, place)
        end

        # A Hash's keys as UTF-8 Symbols; a non-Hash, or a key of another class, refused by its class, naming `place`.
        def keyed(hash, place = nil)
          unless hash.is_a?(::Hash)
            refusal = place ? "#{place} takes values as" : "values come as"

            raise Error, "#{refusal} a Hash, not #{Error.class_of(hash)}"
          end

          hash.transform_keys { named(_1, place) }
        end

        # Names as the wire carries them, a Symbol as its text; any other item left for the wire to refuse, never to_s.
        def names(given)
          return given unless given.is_a?(::Array)

          given.map { _1.is_a?(::Symbol) ? _1.to_s : _1 }
        end

        # `given` as JSON carries it, a refusal naming where it departs from `path`, the place it was given at.
        def value(given, path = "value", depth = 0)
          raise Error, "#{path} is nested deeper than JSON carries" if depth > DEPTH

          case given
          when ::Array then given.each_with_index.map { |item, index| value(item, "#{path}[#{index}]", depth + 1) }
          when ::Hash
            written = given.to_h do |key, item|
              [utf8(key.to_s, "#{path}'s key"), value(item, "#{path}.#{key}", depth + 1)]
            end

            once(written, given, path)
          else scalar(given, path)
          end
        end

        private

        # A key as the Symbol of its text in UTF-8; a key of another class or text refused, naming `place`.
        def named(key, place)
          unless key.is_a?(::String) || key.is_a?(::Symbol)
            refusal = place ? "#{place} takes a name as" : "a name is"

            raise Error, "#{refusal} a String or a Symbol, not #{Error.class_of(key)}"
          end

          utf8(key.to_s, place ? "#{place}'s name" : "a name").to_sym
        end

        # Two keys JSON writes the same, such as :a and "a", refused rather than one dropped, as Python refuses them.
        def once(written, given, path)
          return written if written.size == given.size

          same = given.keys.group_by(&:to_s).values.find { _1.size > 1 }.map(&:inspect).join(" and ")

          raise Error, "#{path || "a Hash"} has #{same}, which JSON writes as one key: keep one"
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
