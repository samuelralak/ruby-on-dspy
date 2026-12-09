# frozen_string_literal: true

module DSPyRb
  # A DSPy program written in Ruby.
  class Module
    include BaseModule

    def call(**inputs)
      Parts.new(self).refuse_changed("#{self.class}#call")

      parent = Execution::Context.current.collector
      collector = Execution::Collector.new(parent ? parent.names : Parts.new(self).names, parent)
      prediction = parent ? run(collector, inputs) : bounded(collector, inputs)

      prediction.with_spend(collector.spend)
    end

    def forward(**)
      raise Error, "#{self.class} defines no forward"
    end

    # A compiled sub-module's are left out, as DSPy keeps one from its optimizers.
    def named_predictors
      Parts.new(self).names(compiled: false).map { |predictor, name| [name, predictor] }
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

    def fields
      named_predictors.to_h { |name, predictor| [name, predictor.fields] }
    end

    def with_fields(fields)
      place = "#{self.class}#with_fields"

      replaced(fields) { |predictor, entries| predictor.with_fields(**Wire::Json.keyed(entries, place)) }
    end

    # DSPy's set_lm on a copy: every predictor's own LM (dspy/primitives/module.py:179-196).
    def with_lm(lm)
      replaced(named_predictors.to_h { |name, _| [name, lm] }) { |predictor, given| predictor.with_lm(given) }
    end

    # DSPy's get_lm: the one LM its predictors hold, nil for none; raised when they hold several, or it holds none.
    def lm
      lms = named_predictors.map { |_, predictor| predictor.lm }.uniq

      lms.size == 1 ? lms.first : raise(Error, "#{self.class} holds no predictor, or its predictors hold several LMs")
    end

    # Whether DSPy marks it compiled, as an optimizer marks the program it gives.
    def compiled?
      instance_variable_get(Parts::MARK) == true
    end

    # GEPA's detailed results, DSPy's to_dict, on the copy a GEPA compile with track_stats: true gives; else nil.
    def detailed_results
      instance_variable_get(Execution::Optimization::RESULTS)
    end

    # DSPy's own JSON state, which DSPy writes to the file at `path`; never a pickle.
    def save(path, save_program: false)
      Execution::Program.new(Parts.new(self)).save(path, save_program:)
    end

    # The state DSPy saved at `path`, applied to this module in place, as DSPy's load does; gives back the module.
    def load(path)
      Execution::Program.new(Parts.new(self)).load(path)
    end

    private

    # A copy with each predictor named here replaced by what the block makes of it and the value given for it.
    def replaced(by_name)
      refuse_unnamed(by_name)

      named = named_predictors.to_h

      replacements = by_name.to_h do |name, given|
        predictor = named.fetch(name.to_s) { raise Error, "#{self.class} has no predictor named #{name}" }

        [predictor, yield(predictor, given)]
      end

      Parts.new(self).substitute(replacements.compare_by_identity)
    end

    # Texts, demos or fields given otherwise than by each predictor's name are refused by their class alone.
    def refuse_unnamed(by_name)
      return if by_name.is_a?(::Hash)

      refusal = "#{self.class} takes its predictors' texts, demos and fields by name, as a Hash"

      raise Error, "#{refusal}, not #{Error.class_of(by_name)}"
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
