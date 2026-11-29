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
        raise Error, "#{place_of("instructions")} takes text, not #{Error.class_of(text)}" unless text.is_a?(::String)

        @instructions = text
      end

      def input(name, type = nil, desc: nil)
        declare(name, "input", type, desc, place_of("input"))
      end

      def output(name, type = nil, desc: nil)
        declare(name, "output", type, desc, place_of("output"))
      end

      def fields
        (@fields || []).dup.freeze
      end

      # Names only, refused as a whole for the builder at `place`: a typed or described field takes the class form.
      def parse(text, place)
        inputs, outputs, *rest = text.split("->", -1).map { |side| side.split(",").map(&:strip).reject(&:empty?) }

        unless outputs && rest.empty? && [*inputs, *outputs].all? { _1.match?(NAME) }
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

      # Refused as declared at `place`, for a field or a tool's argument (`noun`); a keyword alone is named, since a
      # name of another form may be any value given.
      def refuse_name(name, place, noun)
        unless name.match?(NAME)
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

        refuse_hidden(name, place) if role == "output"

        field = { name:, role:, type: type && Types.annotation(type, place), desc: }.compact

        (@fields ||= []) << Wire::Departure.taken(Wire::Field, field, place)
      end

      # Refused as it is declared, by the rule every Prediction keeps.
      def refuse_hidden(name, place)
        Values::Types.shown({ name => nil }, Prediction, "an output", remedy: "name it otherwise in #{place}")
      end

      # Where a refusal says `member` was given: TriageTicket.input, or plainly for a class with no name.
      def place_of(member)
        name ? "#{name}.#{member}" : "an unnamed signature's #{member}"
      end
    end
  end
end
