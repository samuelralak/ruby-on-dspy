# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's History, each message keyed by a signature's fields (adapters/types/history.py:15-77), a ReAct's too.
    class History < ::Hash
      # DSPy's History(messages=[...]), frozen.
      def self.[](messages:)
        unless messages.is_a?(::Array)
          raise Error, "DSPyRb::History takes messages as an Array, not #{Error.class_of(messages)}"
        end

        Types.frozen(new.replace("messages" => messages.each_with_index.map { |message, index| kept(message, index) }))
      end

      # A message's JSON values and DSPy's own types, its keys stripped as DSPy's model strips them (history.py:74).
      def self.kept(message, index)
        place = "DSPyRb::History's messages[#{index}]"
        valued = Types.retyped(Wire::Json.values(Types.carried(message), place), Types.typed(message))
        keyed = valued.transform_keys { _1.to_s.gsub(/\A[[:space:]]+|[[:space:]]+\z/, "") }

        raise Error, "#{place} has two keys DSPy strips to one: keep one" if keyed.size < message.size

        keyed
      end

      private_class_method :kept

      # DSPy's history.messages.
      def messages
        fetch("messages")
      end

      # YAML writes it plain, as JSON carries it, so YAML.safe_load reads it back.
      def encode_with(coder)
        coder.represent_object(nil, Types.carried(to_h))
      end
    end
  end
end
