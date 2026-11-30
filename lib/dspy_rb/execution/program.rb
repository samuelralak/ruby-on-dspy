# frozen_string_literal: true

module DSPyRb
  module Execution
    # A Ruby program as Python holds it for a compile: its parts described, and the state read back applied to a copy.
    class Program
      extend Dry::Initializer

      # The parts of a predictor of any kind, or of a Module, as DSPy sees them.
      param :parts, Wire::Types.Interface(:program, :walk, :marked), reader: :private

      # What Python builds: a predictor's own description, else the program's parts by path and its compiled modules.
      def description
        return program.predictor unless module?(program)

        Wire::RubyProgram.new(ruby: name, compiled: program.compiled?, **held)
      end

      # A copy holding each predictor's instructions and demos by name, marked compiled as DSPy marked the result.
      def applied(state)
        copy = parts.marked(state.compiled)

        module?(copy) ? module_copy(copy, state.predictors) : predictor_copy(copy, state.predictors.first)
      end

      private

      def program
        parts.program
      end

      # Each predictor by the path it is held at, and each compiled module's path.
      def held
        first = {}.compare_by_identity
        held = { parts: [], compiled_modules: [] }

        parts.walk do |path, part|
          if module?(part)
            held[:compiled_modules] << path if part.compiled?
          else
            held[:parts] << part(path, part, first)
          end
        end

        held
      end

      # Its description at the first path it is held at, which a later one names.
      def part(path, predictor, first)
        earlier = first[predictor]

        first[predictor] ||= path
        earlier ? Wire::Part.new(path:, same: earlier) : Wire::Part.new(path:, predictor: predictor.predictor)
      end

      # Python's name for the program's class.
      def name
        program.class.name&.split("::")&.last || program.class.inspect
      end

      def module_copy(marked, predictors)
        texts = predictors.filter_map { [_1.name, _1.instructions] if _1.instructions }.to_h

        marked.with_instructions(texts).with_demos(predictors.to_h { [_1.name, examples(_1)] })
      end

      def predictor_copy(marked, state)
        copy = marked.with_demos(examples(state))

        state.instructions ? copy.with_instructions(state.instructions) : copy
      end

      def examples(state)
        state.demos.map { Values::Example.of(_1) }
      end

      # A Module, which alone has a forward.
      def module?(program)
        program.respond_to?(:forward)
      end
    end
  end
end
