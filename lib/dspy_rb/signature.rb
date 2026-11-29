# frozen_string_literal: true

module DSPyRb
  # A DSPy signature declared in Ruby.
  class Signature
    NAME = /\A[A-Za-z_][A-Za-z0-9_]*\z/

    # Python 3.12's keywords (keyword.kwlist), which no Python field or parameter may be named.
    KEYWORDS = <<~NAMES.split.freeze
      False None True and as assert async await break class continue def del elif else except finally for from global
      if import in is lambda nonlocal not or pass raise return try while with yield
    NAMES

    class << self
      def inherited(subclass)
        super
        subclass.instance_variable_set(:@fields, fields.dup)
        subclass.instance_variable_set(:@instructions, instructions)
      end

      def instructions(text = nil)
        return @instructions if text.nil?
        raise ArgumentError, "instructions are text, not #{text.inspect}" unless text.is_a?(::String)

        @instructions = text
      end

      def input(name, type = nil, desc: nil)
        declare(name, "input", type, desc)
      end

      def output(name, type = nil, desc: nil)
        declare(name, "output", type, desc)
      end

      def fields
        (@fields || []).dup.freeze
      end

      # Names only: a typed or described field takes the class form.
      def parse(text)
        sides = text.split("->", -1)

        if sides.size != 2
          raise ArgumentError,
                "a signature's string form is \"inputs -> outputs\", not #{text.inspect}"
        end

        inputs, outputs = sides.map { |side| side.split(",").map(&:strip).reject(&:empty?) }

        Class.new(self) do
          inputs.each { input(_1) }

          outputs.each { output(_1) }
        end
      end

      # Refused as it is declared, for a field or a tool's argument (`noun`): no Python function or class takes it.
      def refuse_keyword(name, noun)
        return unless KEYWORDS.include?(name)

        raise ArgumentError, "#{name.inspect} is a Python keyword: DSPy takes no #{noun} by that name"
      end

      def for(signature)
        return parse(signature) if signature.is_a?(::String)
        return signature if signature.is_a?(::Class) && signature <= Signature

        raise ArgumentError, "a signature is a DSPyRb::Signature class or its string form, not #{signature.inspect}"
      end

      private

      def declare(name, role, type, desc)
        name = name.to_s

        unless name.match?(NAME)
          raise ArgumentError, "#{name.inspect} is not a field name DSPy takes (the string form names fields only)"
        end

        refuse_keyword(name, "field")
        raise ArgumentError, "#{self} already has a field #{name}" if fields.any? { _1.name == name }

        refuse_hidden(name) if role == "output"

        field = { name:, role:, type: type && Types.annotation(type), desc: }.compact

        (@fields ||= []) << Wire::Departure.taken(Wire::Field, field, "#{self}.#{role}")
      end

      # Refused as it is declared, by the rule every Prediction keeps.
      def refuse_hidden(name)
        Values::Types.shown({ name => nil }, Prediction, "an output")
      end
    end
  end
end
