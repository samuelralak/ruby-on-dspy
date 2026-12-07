# frozen_string_literal: true

module DSPyRb
  # What DSPy's BaseModule gives a predictor and a Module alike: its state as a Hash, through save and load.
  module BaseModule
    # DSPy's dump_state, read back from the file `save` writes, less the versions save adds (base_module.py:230-231).
    def dump_state
      Tempfile.create(["state", ".json"]) do |file|
        save(file.path)

        JSON.load_file(file.path).except("metadata")
      end
    end

    # A state dump_state gave, loaded as `load` loads a file: to a copy of a predictor, in place in a Module.
    def load_state(state)
      # DSPy's load reads saved versions, which a dump has none of (base_module.py:279-280).
      given = { metadata: { dependency_versions: {} }, **Wire::Json.values(state, "#{self.class}#load_state") }

      Tempfile.create(["state", ".json"]) do |file|
        File.write(file.path, JSON.generate(given))

        load(file.path)
      end
    end
  end

  # Internal: the methods it gives are the API, not the module.
  private_constant :BaseModule
end
