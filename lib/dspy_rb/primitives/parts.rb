# frozen_string_literal: true

module DSPyRb
  # A program's parts as DSPy sees them: each Predict and Module it holds by path, the compiled ones frozen.
  class Parts
    extend Dry::Initializer

    # The variable Module#compiled? reads, a name of the gem's apart from a user's own.
    MARK = :@__dspy_rb_compiled

    # A Module, or a predictor of any kind, which holds no parts.
    param :program

    # Each part it holds by its path, a module before its own; `compiled: false` skips what DSPy freezes.
    def walk(prefix = nil, compiled: true, &visit)
      parts_of(program).each do |variable, part|
        path = [prefix, variable.to_s.delete_prefix("@")].compact.join(".")

        next unless compiled || !frozen_by_dspy?(part)

        visit.call(path, part)
        Parts.new(part).walk(path, compiled:, &visit) if part.is_a?(Module)
      end
    end

    # The first name a predictor is held at wins (dspy/primitives/base_module.py:37-39).
    def names(compiled: true)
      {}.compare_by_identity.tap do |found|
        walk(compiled:) { |path, part| found[part] ||= part.component_name(path) unless part.is_a?(Module) }
      end
    end

    # A copy holding, for each predictor `replacements` holds, its replacement, every module on the way copied.
    def substitute(replacements)
      copy = program.dup

      parts_of(program).each do |variable, part|
        replaced = part.is_a?(Module) ? Parts.new(part).substitute(replacements) : replacements.fetch(part, part)

        copy.instance_variable_set(variable, replaced)
      end

      copy
    end

    # The program itself, each predictor `replacements` holds rebound to its replacement, in every module on the way.
    def rebind(replacements)
      writes = bindings(replacements)
      frozen = writes.map(&:first).find(&:frozen?)

      raise Error, "#{program.class}#load loads in place, and cannot change a frozen #{frozen.class}" if frozen

      writes.each { |holder, variable, part| holder.instance_variable_set(variable, part) }

      program
    end

    # A copy marked as an optimizer marks the program it gives: a Module by MARK, holding `replacements`.
    def marked(compiled, replacements = {})
      return substitute(replacements).tap { _1.instance_variable_set(MARK, compiled) } if program.is_a?(Module)

      rebuilt(program.predictor.new(compiled:))
    end

    # The LM DSPy's state names, else the predictor's own, which DSPy's reset copies and a file naming none leave it.
    def held_lm(predictor, described)
      return predictor.lm if described.nil? || predictor.lm&.description == described

      (described.is_a?(Wire::LM) ? LM : DummyLM).new(described)
    end

    # Refused at `place` when it, or a predictor it holds, was built before one of its records changed its fields.
    def refuse_changed(place)
      declared = (module?(program) ? names.keys : [program]).grep(Predict).flat_map { records(_1.predictor) }
      _, changed = declared.find { |name, record| Types.annotation(record, place) != name }

      return unless changed

      raise Error, "#{place} can't run a predictor built before #{changed}'s fields changed: build the predictor again"
    end

    # By its class, so a predictor of the user's with a forward of its own is still a predictor.
    def module?(value)
      value.is_a?(Module)
    end

    protected

    # Each write that changes a part, as the module written, its variable and the part it then holds.
    def bindings(replacements)
      parts_of(program).flat_map do |variable, part|
        next Parts.new(part).bindings(replacements) if part.is_a?(Module)

        replaced = replacements.fetch(part, part)

        replaced.equal?(part) ? [] : [[program, variable, replaced]]
      end
    end

    private

    # A predictor of the program's own kind from its description, keeping its signature and LM, and a ReAct its tools.
    def rebuilt(described)
      kept = { tools: (program.tools if program.is_a?(ReAct)), signature: program.instance_variable_get(:@signature) }

      program.class.new(described, **kept.compact, lm: program.lm)
    end

    # Each record class a predictor's fields and tools declare, by the name its declaration was written under.
    def records(described)
      declared = [*described.fields, *described.tools&.flat_map(&:args)].filter_map(&:custom_types).reduce({}, :merge)

      declared.filter_map { |name, type| [name, Types::Record.class_named(type.ruby)] if type.kind == "Record" }
    end

    # A compiled module DSPy keeps frozen, though a Predict is a parameter, never frozen (base_module.py:36-58).
    def frozen_by_dspy?(part)
      part.compiled? && (part.is_a?(Module) || part.predictor.kind != "predict")
    end

    # DSPy names one in an Array or a Hash `hops[0]` (base_module.py:60-66); the gem takes each in its own variable.
    def parts_of(held)
      held.instance_variables.filter_map do |variable|
        value = held.instance_variable_get(variable)

        next [variable, value] if part?(value)
        next unless holds_parts?(value)

        raise Error, "#{held.class}'s #{variable} holds predictors inside it: hold each in its own variable"
      end
    end

    def part?(value)
      value.is_a?(Predict) || value.is_a?(Module)
    end

    def holds_parts?(value)
      items = value.is_a?(::Hash) ? value.values : value

      items.is_a?(::Array) && items.any? { |item| part?(item) }
    end
  end

  private_constant :Parts
end
