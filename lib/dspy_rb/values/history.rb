# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's History, each message keyed by a signature's fields (adapters/types/history.py:15-77), a ReAct's too.
    class History < ::Hash
      # DSPy's History(messages=[...]): JSON values, keys stripped as its model strips them (history.py:74), frozen.
      def self.[](messages:)
        unless messages.is_a?(::Array)
          raise Error, "DSPyRb::History takes messages as an Array, not #{Error.class_of(messages)}"
        end

        sent = messages.each_with_index.map do |message, index|
          place = "DSPyRb::History's messages[#{index}]"
          keyed = Wire::Json.values(message, place).transform_keys { _1.to_s.gsub(/\A[[:space:]]+|[[:space:]]+\z/, "") }

          raise Error, "#{place} has two keys DSPy strips to one: keep one" if keyed.size < message.size

          keyed
        end

        Types.frozen(new.replace("messages" => sent))
      end

      # DSPy's history.messages.
      def messages
        fetch("messages")
      end

      # YAML writes it plain, as JSON does, so YAML.safe_load reads it back.
      def encode_with(coder)
        coder.represent_object(nil, to_h)
      end
    end
  end
end
