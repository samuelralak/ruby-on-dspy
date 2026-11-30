# frozen_string_literal: true

module DSPyRb
  # One of DSPy's optimizers, which DSPy runs in Python: its compile gives a copy of the program, the program unchanged.
  class Optimizer
    extend Dry::Initializer

    # As `[]` makes them.
    param :options, proc { |given, optimizer| taken_options(given, optimizer.class) }, reader: :private

    # Each of DSPy's options by its name; one left out or given as nil keeps DSPy's default.
    def self.[](**options)
      new(Given.taken(self::OPTIONS, options, name))
    end

    # Options given to `new` of `made`, any other refused by the place alone.
    def self.taken_options(given, made)
      Wire::Departure.taken(Wire::Types.Instance(made::OPTIONS), given, "#{made.name}.new")
    end

    private_class_method :taken_options

    # A copy of a DSPyRb::Predict, its kinds or a Module, compiled on the trainset; each compile option by its name.
    def compile(student, trainset:, **compiling)
      place = "#{self.class.name}#compile"
      compiling = Given.taken(self.class::COMPILING, compiling, place)
      examples = Values::Types::Examples[trainset]

      Execution::Optimization.new(options, compiling).compile(Parts.new(program(student, place)), examples)
    end

    private

    # Refused by its class alone.
    def program(student, place)
      return student if student.is_a?(Predict) || student.is_a?(Module)

      raise Error, "#{place} compiles a DSPyRb::Predict, its kinds or a Module, not #{Error.class_of(student)}"
    end

    # Options as a struct takes them: nil leaves DSPy's default, or is DSPy's None for a name the struct's none takes.
    module Given
      def self.taken(struct, given, place)
        none = given.filter_map { |name, value| name.to_s if value.nil? } & nones(struct)

        Wire::Departure.taken(struct, none.empty? ? given.compact : { **given.compact, none: }, place)
      end

      def self.nones(struct)
        struct.attribute_names.include?(:none) ? struct.schema.key(:none).type.member.values : []
      end
    end

    private_constant :Given
  end
end
