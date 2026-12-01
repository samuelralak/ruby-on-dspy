# frozen_string_literal: true

module DSPyRb
  # One of DSPy's optimizers, which DSPy runs in Python: its compile gives a copy of the program, the program unchanged.
  class Optimizer
    extend Dry::Initializer

    # As `[]` makes them.
    param :options, proc { |given, optimizer| taken_options(given, optimizer.class) }, reader: :private

    # The options as given, whose Ruby objects DSPy calls back: the metric, and a DummyLM's answers.
    param :given, Wire::Types::Strict::Hash, default: proc { {} }, reader: :private

    # Each of DSPy's options by its name; one left out or given as nil keeps DSPy's default.
    def self.[](**options)
      new(Given.taken(self::OPTIONS, options, name), options)
    end

    # Options given to `new` of `made`, any other refused by the place alone; a Ruby metric's callbacks need `[]`.
    def self.taken_options(given, made)
      Wire::Departure.taken(Wire::Types.Instance(made::OPTIONS), given, "#{made.name}.new")
    end

    private_class_method :taken_options

    # A copy of a DSPyRb::Predict, its kinds or a Module, compiled on the trainset; each compile option by its name.
    def compile(student, trainset:, **compiling)
      place = "#{self.class.name}#compile"
      parts = Parts.new(program(student, place))
      taken = Given.taken(self.class::COMPILING, compiling, place)
      examples = Values::Types::Examples[trainset]

      refuse_reserved(student, examples, compiling, place)
      called = { **called_back(compiling[:teacher], place), source: source(student, taken) }

      Execution::Optimization.new(options, taken, **called).compile(parts, examples)
    end

    private

    # A Module's source, read by MIPROv2's program-aware proposer alone (dspy/propose/grounded_proposer.py:284-291).
    def source(student, compiling)
      return unless student.is_a?(Module) && compiling.is_a?(Wire::MIPROv2Compile)

      Source.text(student) unless compiling.program_aware_proposer == false
    end

    # What DSPy calls back: the metric given, the teacher, and the DummyLMs the options name.
    def called_back(teacher, place)
      { metric: given[:metric], teacher:, models: scripts(place) }
    end

    # The DummyLMs the options name; two lists of answers, the one in force's included, can't be told apart.
    def scripts(place)
      models = Given.to_enum(:crossing, given).to_a
      listed = [Execution::Step.new.own_lm, *models].select { Execution::Step.scripted?(_1) }

      return models.grep(DummyLM) if listed.uniq.size < 2

      raise Error,
            "#{place} can't tell two DummyLMs' lists of answers apart, a copy and its original included: use the " \
            "same one in both places, or give the other its answers by text"
    end

    # Refused by its class alone.
    def program(student, place)
      return student if student.is_a?(Predict) || student.is_a?(Module)

      raise Error, "#{place} compiles a DSPyRb::Predict, its kinds or a Module, not #{Error.class_of(student)}"
    end

    # DSPy calls a predictor on each row's inputs (dspy/teleprompt/bootstrap.py:202), so a name it reserves is refused.
    def refuse_reserved(student, examples, compiling, place)
      predictors = [student, compiling[:teacher]].grep(Predict)
      rows = { place => examples, "#{place}'s valset" => compiling[:valset] || [] }

      rows.each do |at, set|
        predictors.product(set.each_with_index.to_a).each do |predictor, (example, index)|
          inputs = example.input_keys ? example.inputs.to_h : {}

          Values::Types.refuse_reserved(inputs, "#{at}'s example #{index}", predictor.predictor.kind)
        end
      end
    end

    # Options as a struct takes them, each by its kind: nil leaves DSPy's default, or is None for a name `none` takes.
    module Given
      def self.taken(struct, given, place)
        none = given.filter_map { |name, value| name.to_s if value.nil? } & nones(struct)
        wired = given.compact.to_h { |name, value| [name, wired(name, value)] }

        Wire::Departure.taken(struct, none.empty? ? wired : { **wired, none: }, place)
      end

      def self.nones(struct)
        struct.attribute_names.include?(:none) ? struct.schema.key(:none).type.member.values : []
      end

      # Each value as it crosses, at any depth: a model as the block makes it, an Example as the wire's, else as given.
      def self.crossing(value, &)
        case value
        when LM, DummyLM then yield value
        when Example then value.wire
        when ::Hash then value.transform_values { crossing(_1, &) }
        when ::Array then value.map { crossing(_1, &) }
        else value
        end
      end

      # The metric and the teacher by their names, since Ruby serves their callbacks; a model by its description.
      def self.wired(name, value)
        case name
        when :metric then Execution::Scorer.new(value.instance_of?(Metric) ? value.description : value).description
        when :teacher then taught(value)
        else crossing(value, &:description)
        end
      end

      # A program's description saying it is the teacher, whose program and tool callbacks then call the teacher.
      def self.taught(teacher)
        return teacher unless teacher.is_a?(Predict) || teacher.is_a?(Module)

        Execution::Program.new(Parts.new(teacher)).description.new(teacher: true)
      end

      private_class_method :wired, :taught
    end

    private_constant :Given
  end
end
