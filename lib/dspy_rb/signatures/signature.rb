# frozen_string_literal: true

module DSPyRb
  # A DSPy signature declared in Ruby.
  class Signature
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
        raise Error, "#{self}.instructions takes text, not #{Error.class_of(text)}" unless text.is_a?(::String)

        @instructions = text
      end

      def input(name, type = nil, desc: nil)
        declare(name, "input", type, desc, "#{self}.input")
      end

      def output(name, type = nil, desc: nil)
        declare(name, "output", type, desc, "#{self}.output")
      end

      def fields
        (@fields || []).dup.freeze
      end

      # Names only, refused as a whole for the builder at `place`: a typed or described field takes the class form.
      def parse(text, place)
        inputs, outputs, *rest = text.split("->", -1).map { |side| side.split(",").map(&:strip).reject(&:empty?) }

        unless outputs && rest.empty? && [*inputs, *outputs].all? { Wire::Types::Identifier.valid?(_1) }
          raise Error,
                "#{place} takes a signature's string form as \"inputs -> outputs\", of names alone: a typed or " \
                "described field takes the class form"
        end

        # Each field refused naming the builder, never the class made here, which has no name.
        Class.new(self) do
          inputs.each { declare(_1, "input", nil, nil, place) }

          outputs.each { declare(_1, "output", nil, nil, place) }
        end
      end

      # A field's or tool argument's name refused at `place`; only a keyword is quoted, as another may be any value.
      def refuse_name(name, place, noun)
        unless Wire::Types::Identifier.valid?(name)
          raise Error, "#{place} takes a name of letters, digits and underscores, not starting with a digit"
        end

        raise Error, "#{place} takes no #{noun} named #{name}, a Python keyword" if KEYWORDS.include?(name)
      end

      # The signature the builder at `place` was given, a class or its string form.
      def for(signature, place)
        return parse(signature, place) if signature.is_a?(::String)
        return signature if signature.is_a?(::Class) && signature <= Signature

        raise Error,
              "#{place} takes a signature as a DSPyRb::Signature class or its string form, not " \
              "#{Error.class_of(signature)}"
      end

      private

      # A field declared at `place`, which a refusal names.
      def declare(name, role, type, desc, place)
        name = name.to_s

        refuse_name(name, place, "field")
        raise Error, "#{place} takes no second field named #{name}" if fields.any? { _1.name == name }

        refuse_output(name, type, place) if role == "output"
        Execution::Inputs.refuse_reserved({ name => nil }, place) if role == "input"

        field = { name:, role:, **Types.written(type, place), desc: }.compact

        (@fields ||= []) << Wire::Departure.taken(Wire::Field, field, place)
      end

      # Refused as it is declared, by the rule every Prediction keeps, and of a type DSPy would read from text.
      def refuse_output(name, type, place)
        held = type.is_a?(Types::Optional) ? type.of : type
        noul = held.equal?(Types::Noul) || (held.is_a?(Values::Declaration) && held.kind == "Noul")
        remedy = "name it otherwise in #{place}"

        Values::Types.shown({ name => nil }, Prediction, "an output", remedy:, asked: noul ? [name] : [])
        Types.refuse_media(type, place)
      end
    end
  end
end
