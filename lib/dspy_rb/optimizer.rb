# frozen_string_literal: true

module DSPyRb
  # One of DSPy's optimizers, which DSPy runs in Python: its compile gives a copy of the program, the program unchanged.
  class Optimizer
    extend Dry::Initializer

    # As `[]` makes them.
    param :options, proc { |given, optimizer| taken_options(given, optimizer.class) }, reader: :private

    # Each of DSPy's options by its name; one left out keeps DSPy's default.
    def self.[](**options)
      new(Wire::Departure.taken(self::OPTIONS, options, name))
    end

    # Options given to `new` of `made`, any other refused by the place alone.
    def self.taken_options(given, made)
      Wire::Departure.taken(Wire::Types.Instance(made::OPTIONS), given, "#{made.name}.new")
    end

    private_class_method :taken_options

    # A copy of a DSPyRb::Predict, its kinds or a Module, compiled on the trainset; each compile option by its name.
    def compile(student, trainset:, **compiling)
      place = "#{self.class.name}#compile"
      compiling = Wire::Departure.taken(self.class::COMPILING, compiling, place)
      examples = Values::Types::Examples[trainset]

      Execution::Optimization.new(options, compiling).compile(Parts.new(program(student, place)), examples)
    end

    private

    # Refused by its class alone.
    def program(student, place)
      return student if student.is_a?(Predict) || student.is_a?(Module)

      raise Error, "#{place} compiles a DSPyRb::Predict, its kinds or a Module, not #{Error.class_of(student)}"
    end
  end
end
