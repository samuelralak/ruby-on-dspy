# frozen_string_literal: true

module DSPyRb
  module Execution
    # One of DSPy's optimizers, asked from the context in force: DSPy compiles the student, read back onto a copy.
    class Optimization
      extend Dry::Initializer

      # Any optimizer's options, and its compile's beside the student and trainset.
      param :optimizer, Wire::OPTIMIZER_OPTIONS.map { Wire::Types.Instance(_1) }.reduce(:|), reader: :private
      param :compiling, Wire::COMPILE_OPTIONS.map { Wire::Types.Instance(_1) }.reduce(:|), reader: :private

      # DSPy's compile of the student's parts on the trainset's Examples, under the gates and listeners in force.
      def compile(student, trainset)
        program = Program.new(student)
        fields = { optimizer:, compiling:, student: program.description, trainset: trainset.map(&:wire) }

        Step.new.ask(Wire::Compile, Wire::Compiled, **fields) { |reply, _| program.applied(reply.state) }
      end
    end
  end
end
