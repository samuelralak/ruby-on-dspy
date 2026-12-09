# frozen_string_literal: true

module DSPyRb
  # DSPy's Predict, which Python builds afresh for each call: DSPyRb::Predict[signature, instructions: "..."].
  class Predict
    extend Dry::Initializer
    include BaseModule

    # What Python builds it from, read through `predictor`, which takes its LM's description from `lm`.
    param :predictor, proc { |given, program| described(given, program.class) }, reader: false

    # The named Signature class it was built from, whose source MIPROv2 reads; an anonymous one can't be Marshal'd.
    option :signature, proc { _1 if _1&.name }, default: proc {}, reader: :private

    # DSPy's lm, its own LM, ahead of the one in force; a DummyLM keeps its answers here.
    option :lm, proc { |given, program| held(given, program.class) }, default: proc {}

    # Its own LM and the options its calls send, as DSPy's set_lm and Predict(signature, **config) set them.
    def self.[](signature, instructions: nil, demos: nil, lm: nil, config: nil)
      built(signature, { kind: "predict" }, instructions:, demos:, config:).with_lm(lm)
    end

    # Python's description of a predictor of its form (`kind`, and a ChainOfThought's `reasoning`) for `signature`.
    def self.built(signature, form, instructions: nil, demos: nil, config: nil)
      signature = Signature.for(signature, name)
      instructions ||= signature.instructions
      demos &&= Values::Types::Examples[demos].map(&:wire)

      described = { fields: signature.fields, instructions:, demos:, config:, **form }

      new(Wire::Departure.taken(Wire::Predictor, described.compact, name), signature:)
    end

    # An LM, a DummyLM or none; anything else refused naming `kind`, never quoting it.
    def self.held(lm, kind)
      return lm if lm.nil? || LMS.valid?(lm)

      raise Error, "#{kind} cannot take lm as given"
    end

    # The description `new` takes for `kind`; anything else refused, naming its builder, as ReAct[signature, tools:].
    def self.described(given, kind)
      return Values::Markers.refuse_marked(given, "a #{kind.name}") if given.is_a?(Wire::Predictor)

      parameters = kind.method(:[]).parameters
      needed = parameters.filter_map { |form, argument| { req: argument, keyreq: "#{argument}:" }[form] }
      builder = "#{kind.name}[#{needed.join(", ")}]"

      raise Error, "#{kind.name}.new takes the description Python builds it from: make one with #{builder}"
    end

    private_class_method :built, :described, :held

    def call(lm: nil, config: nil, **inputs)
      raise Error, "#{self.class}#call cannot take lm as given" unless lm.nil? || LMS.valid?(lm)

      Parts.new(self).refuse_changed("#{self.class}#call")
      Execution::Step.new(self, lm:).call(predictor, inputs, config:)
    end

    def with_instructions(text)
      changed = { **predictor.attributes, instructions: text }

      rebuilt(Wire::Departure.taken(Wire::Predictor, changed, "#{self.class}#with_instructions"))
    end

    def with_demos(examples)
      rebuilt(predictor.new(demos: Values::Types::Examples[examples].map(&:wire)))
    end

    # A copy holding DSPy's decision settings given for each output, an output's whole; nil removes one.
    def with_fields(**entries)
      given = { **fields, **Wire::Json.values(entries, "#{self.class}#with_fields") }.compact
      kept = predictor.attributes.except(:decisions)

      rebuilt(Wire::Predictor.new(given.empty? ? kept : { **kept, decisions: given }))
    end

    # DSPy's set_criteria, on a copy: one output's criteria, its other settings kept.
    def with_criteria(name, criteria)
      output = Wire::Json.keyed({ name => criteria }, "#{self.class}#with_criteria").keys.first

      with_fields(output => { **fields.fetch(output, {}), "criteria" => criteria })
    end

    # The decision settings given for each output, frozen; {} when none.
    def fields
      Values::Types.frozen(predictor.decisions || {})
    end

    # DSPy's set_lm on a copy: the LM its calls go to ahead of the one in force; nil removes it.
    def with_lm(lm)
      rebuilt(predictor, lm:)
    end

    # Whether DSPy marks it compiled, as an optimizer marks the program it gives.
    def compiled?
      predictor.compiled == true
    end

    # GEPA's detailed results, DSPy's to_dict, on the copy a GEPA compile with track_stats: true gives; else nil.
    def detailed_results
      instance_variable_get(Execution::Optimization::RESULTS)
    end

    # DSPy's own JSON state, which DSPy writes to the file at `path`; never a pickle.
    def save(path, save_program: false)
      Execution::Program.new(Parts.new(self)).save(path, save_program:)
    end

    # A copy holding the state DSPy saved at `path`, as its other changes give one.
    def load(path)
      Execution::Program.new(Parts.new(self)).load(path)
    end

    # The Examples DSPy shows the model before the inputs.
    def demos
      (predictor.demos || []).map { Values::Example.of(_1) }
    end

    # The text given here or in its signature; nil leaves DSPy's default.
    def given_instruction
      predictor.instructions
    end

    # The text DSPy holds: the one given, else DSPy's default, read back.
    def instruction
      given_instruction || Execution::Step.new(self).described(predictor)
    end

    def component_name(name)
      name
    end

    # What Python builds it from, its own LM's description in it.
    def predictor
      Wire::Predictor.new({ **@predictor.attributes, lm: lm&.description }.compact)
    end

    private

    def rebuilt(predictor, lm: self.lm)
      self.class.new(predictor, signature:, lm:)
    end
  end
end
