# frozen_string_literal: true

module DSPyRb
  module Execution
    # A Ruby program as Python holds it for a compile, a save, a load or a stream: its parts described, a state applied.
    class Program
      extend Dry::Initializer

      # The parts of a predictor of any kind, or of a Module, as DSPy sees them.
      param :parts, Wire::Types.Interface(:program, :walk, :marked, :module?, :rebind, :held_lm), reader: :private

      # What Python builds: a predictor's own description, else the program's parts by path and its compiled modules.
      def description
        return program.predictor unless parts.module?(program)

        Wire::RubyProgram.new(ruby: name, compiled: program.compiled?, **held)
      end

      # A copy holding each predictor's instructions, demos, fields and LM by name, marked compiled as DSPy marked it.
      def applied(state)
        return parts.marked(state.compiled, replacements(state.predictors)) if parts.module?(program)

        predictor_copy(parts.marked(state.compiled), state.predictors.first)
      end

      # DSPy's streamify of a Module, run whole in Python, its forward called back as an evaluate calls it.
      def streamed(inputs, listeners, &)
        raised = nil

        serve = lambda do |_call|
          program.call(**inputs)
        rescue StandardError => e
          raise raised = e
        end

        # Python's stand-in takes none: forward gets them as Module#call gives them, never a copy through JSON.
        Step.new.call(description, {}, serve:, listeners:, &)
      rescue DSPyError => e
        # Python raises a predictor's own error in forward's place, with the whole spend; any other is forward's own.
        raise e if raised.nil? || raised.is_a?(DSPyError)

        raise raised, cause: raised.cause
      end

      # DSPy's save of its state to the JSON file at `path`; a pickle is never written.
      def save(path, save_program:)
        place = "#{program.class}#save"

        raise Error, "#{place} saves DSPy's JSON state, never a pickle: save_program: true is refused" if save_program

        file = json_file(path, place, "writes")
        folder = File.dirname(file)

        # DSPy doesn't make the folder, and its error then suggests a pickle (base_module.py:229-240).
        raise Error, "#{place} finds no folder for the path: create it first" unless File.directory?(folder)

        Context.reply(Wire::SaveState, Wire::StateSaved, program: description, path: file)

        nil
      end

      # DSPy's dump_state, its keys as JSON carries them.
      def dump_state
        Context.reply(Wire::SaveState, Wire::StateSaved, program: description).state
      end

      # DSPy's load of the JSON file at `path`: in place for a Module, as DSPy's load is, to a copy for a predictor.
      def load(path)
        loaded(json_file(path, "#{program.class}#load", "reads"))
      end

      # DSPy's load_state of a state dump_state gave, held as load holds a file's.
      def load_state(state)
        loaded(state)
      end

      private

      def program
        parts.program
      end

      def loaded(source)
        state = Context.reply(Wire::LoadState, Wire::StateLoaded, program: description, source:).state

        parts.module?(program) ? parts.rebind(replacements(state.predictors)) : applied(state)
      end

      # Each predictor by the path it is held at, and each compiled module's path.
      def held
        first = {}.compare_by_identity
        held = { parts: [], compiled_modules: [] }

        parts.walk do |path, part|
          if parts.module?(part)
            held[:compiled_modules] << path if part.compiled?
          else
            held[:parts] << part(path, part, first)
          end
        end

        held
      end

      # Its description at the first path it is held at, which a later one names, and the first path its model is at.
      def part(path, predictor, first)
        earlier = first[predictor]

        first[predictor] ||= path

        return Wire::Part.new(path:, same: earlier) if earlier

        model = predictor.lm
        lm_from = model && first[model]

        first[model] ||= path if model

        Wire::Part.new({ path:, predictor: predictor.predictor, lm_from: }.compact)
      end

      # Python's name for the program's class.
      def name
        program.class.name&.split("::")&.last || program.class.inspect
      end

      # Each predictor read back, by identity, to the copy holding its state.
      def replacements(predictors)
        named = program.named_predictors.to_h

        replaced = predictors.to_h do |state|
          predictor = named.fetch(state.name)

          [predictor, predictor_copy(predictor, state)]
        end

        replaced.compare_by_identity
      end

      def predictor_copy(marked, state)
        demoed = marked.with_demos(examples(state)).with_lm(parts.held_lm(marked, state.lm))
        copy = state.decisions ? demoed.with_fields(**state.decisions) : demoed

        state.instructions ? copy.with_instructions(state.instructions) : copy
      end

      def examples(state)
        state.demos.map { Values::Example.of(_1) }
      end

      # The file at `path` in full, as the wire takes it; only .json, which DSPy reads as JSON, so never a pickle.
      def json_file(path, place, verb)
        unless path.respond_to?(:to_path) || path.respond_to?(:to_str)
          raise Error, "#{place} takes a path as a String or a Pathname, not #{Error.class_of(path)}"
        end

        file = Wire::Types::Path[path]

        return file if File.extname(file) == ".json"

        raise Error, "#{place} #{verb} DSPy's JSON state: the path must end in .json"
      rescue Dry::Types::CoercionError
        why = "its to_path gives no String, its ~ can't be expanded, or it holds a null byte"

        # No cause: Ruby's error quotes the path, which can hold a user's name.
        raise Error, "#{place} can't use this path: #{why}", cause: nil
      end
    end
  end
end
