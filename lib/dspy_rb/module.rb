# frozen_string_literal: true

module DSPyRb
  # A DSPy program written in Ruby.
  class Module
    def call(**inputs)
      parent = Execution::Context.current.collector
      collector = Execution::Collector.new(parent ? parent.names : names, parent)
      prediction = parent ? run(collector, inputs) : bounded(collector, inputs)

      prediction.with_spend(collector.spend)
    end

    def forward(**)
      raise Error, "#{self.class} defines no forward"
    end

    # A compiled sub-module's are left out, as DSPy keeps one from its optimizers.
    def named_predictors
      names(compiled: false).map { |predictor, name| [name, predictor] }
    end

    def instructions
      named_predictors.to_h { |name, predictor| [name, predictor.instruction] }
    end

    def with_instructions(texts)
      replaced(texts, &:with_instructions)
    end

    def demos
      named_predictors.to_h { |name, predictor| [name, predictor.demos] }
    end

    def with_demos(demos)
      replaced(demos, &:with_demos)
    end

    # Whether DSPy marks it compiled, as an optimizer marks the program it gives.
    def compiled?
      @__dspy_rb_compiled == true
    end

    protected

    # Each part it holds by its path, a module before its own; `compiled: false` skips what DSPy freezes.
    def walk(prefix = nil, compiled: true, &visit)
      parts.each do |variable, part|
        path = [prefix, variable.to_s.delete_prefix("@")].compact.join(".")

        next unless compiled || !frozen_by_dspy?(part)

        visit.call(path, part)
        part.walk(path, compiled:, &visit) if part.is_a?(Module)
      end
    end

    def substitute(replacements)
      copy = dup

      parts.each do |variable, part|
        replaced = part.is_a?(Module) ? part.substitute(replacements) : replacements.fetch(part, part)

        copy.instance_variable_set(variable, replaced)
      end

      copy
    end

    private

    # A copy marked as an optimizer marks the program it gives, under a name of the gem's, apart from a user's own.
    def with_compiled(compiled)
      dup.tap { _1.instance_variable_set(:@__dspy_rb_compiled, compiled) }
    end

    # A copy with each predictor named here replaced by what the block makes of it and the value given for it.
    def replaced(by_name)
      refuse_unnamed(by_name)

      named = named_predictors.to_h

      replacements = by_name.to_h do |name, given|
        predictor = named.fetch(name.to_s) { raise Error, "#{self.class} has no predictor named #{name}" }

        [predictor, yield(predictor, given)]
      end

      substitute(replacements.compare_by_identity)
    end

    # Texts or demos given otherwise than by each predictor's name are refused by their class alone.
    def refuse_unnamed(by_name)
      return if by_name.is_a?(::Hash)

      raise Error,
            "#{self.class} takes its predictors' texts and demos by name, as a Hash, not #{Error.class_of(by_name)}"
    end

    # The first name a predictor is held at wins (dspy/primitives/base_module.py:37-39).
    def names(compiled: true)
      {}.compare_by_identity.tap do |found|
        walk(compiled:) { |path, part| found[part] ||= part.component_name(path) unless part.is_a?(Module) }
      end
    end

    # A compiled module DSPy keeps frozen, though a Predict is a parameter, never frozen (base_module.py:36-58).
    def frozen_by_dspy?(part)
      part.compiled? && (part.is_a?(Module) || part.predictor.kind != "predict")
    end

    # DSPy names one in an Array or a Hash `hops[0]` (base_module.py:60-66); the gem takes each in its own variable.
    def parts
      instance_variables.filter_map do |variable|
        value = instance_variable_get(variable)

        next [variable, value] if part?(value)
        next unless holds_parts?(value)

        raise Error, "#{self.class}'s #{variable} holds predictors inside it: hold each in its own variable"
      end
    end

    def part?(value)
      value.is_a?(Predict) || value.is_a?(Module)
    end

    def holds_parts?(value)
      items = value.is_a?(::Hash) ? value.values : value

      items.is_a?(::Array) && items.any? { |item| part?(item) }
    end

    def run(collector, inputs)
      prediction = Execution::Context.within(Execution::Context.current.new(collector:)) { forward(**inputs) }

      return prediction if prediction.is_a?(Prediction)

      raise Error, "#{self.class}#forward returned #{Error.class_of(prediction)}, not a DSPyRb::Prediction"
    end

    # A kept error is the call's own, raised though forward rescued it or raised another.
    def bounded(collector, inputs)
      outcome = begin
        run(collector, inputs)
      rescue StandardError
        raise unless collector.stopped
      end

      raise collector.stopped if collector.stopped

      outcome
    end
  end
end
