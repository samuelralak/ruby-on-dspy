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
      raise Error, "#{refusing_name} defines no forward"
    end

    def named_predictors
      names.map { |predictor, name| [name, predictor] }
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

    protected

    def walk(prefix, &visit)
      parts.each do |variable, part|
        name = [prefix, variable.to_s.delete_prefix("@")].compact.join(".")

        part.is_a?(Module) ? part.walk(name, &visit) : visit.call(name, part)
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

    # A copy with each predictor named here replaced by what the block makes of it and the value given for it.
    def replaced(by_name)
      refuse_unnamed(by_name)

      named = named_predictors.to_h
      replacements = {}.compare_by_identity

      by_name.each do |name, given|
        predictor = named.fetch(name.to_s) { raise Error, "#{refusing_name} has no predictor named #{name}" }

        replacements[predictor] = yield(predictor, given)
      end

      substitute(replacements)
    end

    # Texts or demos given otherwise than by each predictor's name are refused by their class alone.
    def refuse_unnamed(by_name)
      return if by_name.is_a?(::Hash)

      raise Error,
            "#{refusing_name} takes its predictors' texts and demos by name, as a Hash, not #{Error.class_of(by_name)}"
    end

    # The first name a predictor is held at wins (dspy/primitives/base_module.py:81).
    def names
      found = {}.compare_by_identity

      walk(nil) { |name, predictor| found[predictor] ||= predictor.component_name(name) }

      found
    end

    # DSPy would name one in an Array or a Hash `hops[0]`, which no tuner takes.
    def parts
      instance_variables.filter_map do |variable|
        value = instance_variable_get(variable)

        next [variable, value] if part?(value)
        next unless holds_parts?(value)

        raise Error, "#{refusing_name}'s #{variable} holds predictors inside it: hold each in its own variable"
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

      raise Error, "#{refusing_place("forward")} returned #{Error.class_of(prediction)}, not a DSPyRb::Prediction"
    end

    # A stop thrown in forward unwinds to here past every rescue; one met on another thread is kept.
    def bounded(collector, inputs)
      outcome = begin
        catch(collector) { run(collector, inputs) }
      rescue StandardError
        raise unless collector.stopped
      end

      raise collector.stopped if collector.stopped

      outcome
    end

    # Its class as a refusal names it, plainly when it has no name.
    def refusing_name
      self.class.name || "an unnamed module"
    end

    # Where a refusal says `member` is: Answer#forward, or plainly for a class with no name.
    def refusing_place(member)
      self.class.name ? "#{refusing_name}##{member}" : "#{refusing_name}'s #{member}"
    end
  end
end
