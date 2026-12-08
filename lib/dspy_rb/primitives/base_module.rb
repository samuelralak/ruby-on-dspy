# frozen_string_literal: true

module DSPyRb
  # What DSPy's BaseModule gives a predictor and a Module alike: its state as a Hash, through save and load.
  module BaseModule
    # DSPy's dump_state, as JSON carries it.
    def dump_state
      Execution::Program.new(Parts.new(self)).dump_state
    end

    # DSPy's load_state of a state dump_state gave: to a copy of a predictor, in place in a Module, as load does.
    def load_state(state)
      Execution::Program.new(Parts.new(self)).load_state(Wire::Json.values(state, "#{self.class}#load_state"))
    end
  end

  # Internal: the methods it gives are the API, not the module.
  private_constant :BaseModule
end
