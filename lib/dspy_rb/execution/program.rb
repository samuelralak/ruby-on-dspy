# frozen_string_literal: true

module DSPyRb
  module Execution
    # A Ruby program as Python holds it for a compile: its parts described, and the state read back applied to a copy.
    class Program
      extend Dry::Initializer

      # DSPy's own name for a program itself, as the paths of its compiled modules name it.
      ROOT = "self"

      # A predictor of any kind, or a Module; their walk and mark are the gem's own, private to users.
      param :program, Wire::Types.Interface(:compiled?), reader: :private

      # What Python builds: a predictor's own description, else the program's parts by path and its compiled modules.
      def description
        return program.predictor unless walks?(program)

        Wire::RubyProgram.new(ruby: name, **held)
      end

      # A copy holding each predictor's instructions and demos by name, marked compiled as DSPy marked the result.
      def applied(state)
        copy = walks?(program) ? module_copy(state.predictors) : predictor_copy(state.predictors.first)

        copy.compiled? == state.compiled ? copy : copy.__send__(:with_compiled, state.compiled)
      end

      private

      # Each predictor by the path it is held at, and each compiled module's path, the program's own first.
      def held
        first = {}.compare_by_identity
        held = { parts: [], compiled: program.compiled? ? [ROOT] : [] }

        program.__send__(:walk) do |path, part|
          if walks?(part)
            held[:compiled] << path if part.compiled?
          else
            held[:parts] << part(path, part, first)
          end
        end

        held
      end

      # Its description at the first path it is held at, which a later one names.
      def part(path, predictor, first)
        held = first[predictor]

        first[predictor] ||= path
        held ? Wire::Part.new(path:, same: held) : Wire::Part.new(path:, predictor: predictor.predictor)
      end

      # Python's name for the program's class.
      def name
        program.class.name&.split("::")&.last || program.class.inspect
      end

      def module_copy(predictors)
        texts = predictors.filter_map { [_1.name, _1.instructions] if _1.instructions }.to_h

        program.with_instructions(texts).with_demos(predictors.to_h { [_1.name, examples(_1)] })
      end

      def predictor_copy(state)
        copy = program.with_demos(examples(state))

        state.instructions ? copy.with_instructions(state.instructions) : copy
      end

      def examples(state)
        state.demos.map { Values::Example.of(_1) }
      end

      # A Module, which alone walks its parts.
      def walks?(program)
        program.respond_to?(:walk, true)
      end
    end
  end
end
