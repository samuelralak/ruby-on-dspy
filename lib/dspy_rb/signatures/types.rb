# frozen_string_literal: true

module DSPyRb
  # The types a signature's fields may name, each as the Python annotation DSPy parses.
  module Types
    # True or false.
    module Boolean
      # Membership, as every other field type answers it.
      def self.===(other)
        [true, false].include?(other)
      end
    end

    List = Values::List
    Dict = Values::Dict
    Optional = Values::Optional
    Literal = Values::Literal
    History = Values::History
    Image = DSPyRb::Image
    Audio = DSPyRb::Audio
    Noul = Values::Noul
    Score = Values::Score
    Choice = Values::Choice
    Record = Values::Record
    RecordField = Values::RecordField

    # The types a placeholder writes, made in Python from their data; each record class is its base's singleton's.
    DECLARED = [Literal, Values::Declaration, Record.singleton_class].freeze

    ANNOTATIONS = {
      ::String => "str",
      ::Integer => "int",
      ::Float => "float",
      Boolean => "bool",
      History => "dspy.History",
      Image => "dspy.Image",
      Audio => "dspy.Audio",
      File => "dspy.File",
      Noul => "dspy.experimental.Noul"
    }.freeze

    # The types a field may name, as a refusal lists them.
    VOCABULARY = "String, Integer, Float, Types::Boolean, Types::History, Types::Image, Types::Audio, Types::File, " \
                 "Types::Noul, a Types::Noul[...], Types::Score[...] or Types::Choice[...], a Types::Record class, " \
                 "or a List, Dict, Optional or Literal of those"

    class << self
      # The annotation of a type given at `place`, the declaration a refusal names.
      def annotation(type, place)
        ANNOTATIONS.fetch(type) { composite(type, place) }
      end

      # Whether `type` holds one of `kinds` at any depth, told by the type, never by its annotation's text.
      def holds?(type, kinds)
        leaves(type).any? { |leaf| kinds.any? { leaf.equal?(_1) } }
      end

      # A field's or argument's annotation, each declared type in it by the name the annotation gives it; none for nil.
      def written(type, place)
        return {} if type.nil?

        found = leaves(type).filter_map { |leaf| declaration(leaf, place) if DECLARED.any? { leaf.is_a?(_1) } }

        { type: annotation(type, place), custom_types: (found.to_h unless found.empty?) }
      end

      def refuse_media(type, place)
        return unless holds?(type, [Image, Audio, File])

        raise Error, "#{place} takes no Image, Audio or File, which DSPy would read from the model's text"
      end

      # A tool argument's type that DSPy makes an object of, which the Ruby tool would get as a plain Hash.
      def refuse_hashed(type, place)
        kept = if holds?(type, [History]) then "History"
               elsif leaves(type).any? { _1.equal?(Noul) || _1.is_a?(Values::Declaration) } then "Noul, Score or Choice"
               end

        raise Error, "#{place} takes no #{kept}, which a Ruby tool would get as a plain Hash: declare a Dict" if kept
      end

      private

      def composite(type, place)
        case type
        when List then "list[#{annotation(type.of, place)}]"
        when Dict then "dict[#{annotation(type.key, place)}, #{annotation(type.value, place)}]"
        when Optional then "Optional[#{annotation(type.of, place)}]"
        when *DECLARED then declaration(type, place).first
        else
          # A class by its name, as code names it; any other object by its class alone.
          given = type.is_a?(::Module) ? type : Error.class_of(type)

          raise Error, "#{place} takes a type that is #{VOCABULARY}, not #{given}"
        end
      end

      # The types `type` is made of, at any depth, a record's fields' before the record; `within` the records around it.
      def leaves(type, within = [])
        case type
        when List, Optional then leaves(type.of, within)
        when Dict then leaves(type.key, within) + leaves(type.value, within)
        when Record.singleton_class
          raise Error, "#{type} holds itself, which a record can't" if within.include?(type)

          [*type.fields.flat_map { leaves(_1.type, [*within, type]) }, type]
        else [type]
        end
      end

      # Its name in the annotation, the same in every process for equal declarations, and the data DSPy makes it from.
      def declaration(type, place)
        return record(type, place) if type.is_a?(Record.singleton_class)

        kind, options = type.is_a?(Literal) ? ["Literal", type.values] : [type.kind, type.options]
        carried = Wire::Json.value(options, "#{place}'s #{kind}")

        ["Decision_#{Digest::SHA256.hexdigest(JSON.generate([kind, carried]))}", { kind:, options: carried }]
      end

      # A record's: its Ruby name, and each field written as a tool's argument is, its declared types written apart.
      def record(type, place)
        raise Error, "#{place} takes a named subclass of Types::Record" unless type.name && type < Record

        place = "#{type}.field"

        fields = type.fields.map do |field|
          refuse_media(field.type, place)

          { **field.to_h, type: annotation(field.type, place), default: Wire::Json.value(field.default, place) }.compact
        end

        { kind: "Record", ruby: type.name, fields: }.then { ["Decision_#{Digest::SHA256.hexdigest(JSON.generate(_1))}", _1] }
      end
    end
  end
end
