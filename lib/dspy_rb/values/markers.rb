# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's custom-type markers (dspy/adapters/types/base_type.py:15-16), which DSPy reserves for its own types.
    module Markers
      TEXTS = %w[<<CUSTOM-TYPE-START-IDENTIFIER>> <<CUSTOM-TYPE-END-IDENTIFIER>>].freeze

      class << self
        # `value`, refused at `place` alone when its text holds DSPy's markers, which the refusal never quotes.
        def refuse_marked(value, place)
          return value unless marked?(value)

          raise Error, marked(place)
        end

        def marked(place)
          "#{place} holds DSPy's custom-type markers, which DSPy reserves for its own types: " \
            "remove the markers from the text"
        end

        # A key read by its to_s, as Wire::Json writes it; text ASCII can't be found in is left to Wire::Json.
        def marked?(value)
          case value
          when ::String, ::Symbol then value.encoding.ascii_compatible? && TEXTS.any? { value.to_s.include?(_1) }
          when ::Hash then marked?(value.flat_map { |key, item| [key.to_s, item] })
          when ::Array then value.any? { marked?(_1) }
          when Dry::Struct then marked?(value.to_h)
          else false
          end
        end
      end
    end
  end
end
