# frozen_string_literal: true

module DSPyRb
  module Execution
    # One of DSPy's optimizers, asked from the context in force: DSPy compiles the student, read back onto a copy.
    class Optimization
      extend Dry::Initializer

      # The variable a program's detailed_results reads, a name of the gem's apart from a user's own.
      RESULTS = :@__dspy_rb_detailed_results

      # Any optimizer's options, and its compile's beside the student and trainset.
      param :optimizer, Wire::OPTIMIZER_OPTIONS.map { Wire::Types.Instance(_1) }.reduce(:|), reader: :private
      param :compiling, Wire::COMPILE_OPTIONS.map { Wire::Types.Instance(_1) }.reduce(:|), reader: :private

      # What the options name that DSPy calls back: the metric, the teacher, and DummyLMs, whose answers Ruby keeps.
      option :metric, Values::Types::Metric, default: proc {}, reader: :private
      option :teacher, Wire::Types.Interface(:call).optional, default: proc {}, reader: :private
      option :models, Wire::Types::Strict::Array, default: proc { [] }, reader: :private

      # The student's Ruby source, for an optimizer that reads a Python program's: MIPROv2's proposer, SIMBA's rules.
      option :source, Wire::Types::Strict::String.optional, default: proc {}, reader: :private

      # DSPy's compile of the student's parts on the trainset's Examples, under the gates and listeners in force.
      def compile(student, trainset, &)
        program = Program.new(student)
        serve = ->(message) { served(student.program, message) }
        fields = { optimizer:, compiling:, student: described(program), trainset: trainset.map(&:wire) }

        holding do
          Step.new.ask(Wire::Compile, Wire::Compiled, serve:, **fields) do |reply, _|
            reported(reply, &)

            detailed(program.applied(reply.state), reply)
          end
        end
      end

      private

      # The student's description, holding its Ruby source where one is given.
      def described(program)
        source ? program.description.new(source:) : program.description
      end

      # The block given ReAnchor's report, frozen, which DSPy keeps on the optimizer, not the program.
      def reported(reply)
        yield Values::Types.frozen(reply.report) if reply.report
      end

      # The copy, holding GEPA's detailed results, DSPy's own types in them held again, frozen, where DSPy gave them.
      def detailed(copy, reply)
        results = Values::Types.retyped(reply.results, reply.typed)

        results ? copy.tap { _1.instance_variable_set(RESULTS, Values::Types.frozen(results)) } : copy
      end

      # The DummyLMs held for code DSPy calls back, whose LM in force may be one of them.
      def holding(&)
        Context.within(Context.current.new(held: [*Context.current.held, *models]), &)
      end

      # The program on a row's inputs, the teacher's when its callback says so; the metric; a tool; a DummyLM's answer.
      def served(student, message)
        case message
        when Wire::ProgramCall then called(message, student)
        when Wire::MetricCall then Scorer.new(metric).call(message)
        when Wire::ToolCall then Toolbox.new(whose(message, student).tools).call(message)
        when Wire::NextCall then models.find { Step.scripted?(_1) }.next_index
        else raise Error, "a compile takes no #{message.kind} callback"
        end
      end

      # The program on a row's inputs, DSPy's own types among them held again.
      def called(message, student)
        whose(message, student).call(**Values::Types.retyped(message.inputs, message.typed))
      end

      # The teacher's program or tools when its callback says so, else the student's.
      def whose(message, student)
        message.teacher ? teacher : student
      end
    end
  end
end
