# frozen_string_literal: true

module DSPyRb
  # A DSPy signature declared in Ruby.
  class Signature
    NAME = /\A[A-Za-z_][A-Za-z0-9_]*\z/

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

      def input(name, type = nil, desc: nil) = declare(name, "input", type, desc)
      def output(name, type = nil, desc: nil) = declare(name, "output", type, desc)

      def fields = (@fields || []).dup.freeze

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

        raise ArgumentError, "#{self} already has a field #{name}" if fields.any? { _1.name == name }

        refuse_hidden(name) if role == "output"

        field = { name:, role:, type: type && Types.annotation(type), desc: }.compact

        (@fields ||= []) << Wire::Field.new(field)
      end

      # An output is read as prediction.name, which a method of Prediction's would answer instead.
      def refuse_hidden(name)
        return unless Prediction.public_method_defined?(name)

        raise ArgumentError, "an output named #{name} would be hidden by DSPyRb::Prediction##{name}: name it otherwise"
      end
    end
  end
end
