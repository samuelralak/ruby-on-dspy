# frozen_string_literal: true

module DSPyRb
  # The `dspy-rb setup` and `dspy-rb doctor` commands, which exe/dspy-rb alone loads.
  module CLI
    # sysexits' EX_USAGE.
    USAGE = 64

    # One of doctor's checks.
    class Check < Dry::Struct
      schema schema.strict
      attribute :name, Wire::Types::Name
      attribute :passed, Wire::Types::Strict::Bool
      attribute :detail, Wire::Types::Text
    end

    class << self
      def run(arguments, out: $stdout, err: $stderr)
        case arguments
        in ["setup"] then setup(out)
        in ["doctor"] then doctor(out)
        else
          err.puts("usage: dspy-rb setup | dspy-rb doctor")
          USAGE
        end
      end

      def checks
        [
          uv,
          check("python folder", Dir.exist?(Setup::Environment.python_folder), Setup::Environment.python_folder),
          environment,
          *served
        ]
      end

      private

      def setup(out)
        Setup::Environment.setup(out:)
        0
      end

      def doctor(out)
        found = checks

        found.each { |check| out.puts("#{check.passed ? "ok  " : "FAIL"} #{check.name}: #{check.detail}") }

        found.all?(&:passed) ? 0 : 1
      end

      def uv
        found = Setup::Uv.found(Setup::Environment.uv_path)

        return check("uv", true, "#{Setup::Uv.version(found)} at #{found}") if found

        check("uv", false, "none: `dspy-rb setup` fetches uv #{Setup::Uv::RELEASE}")
      end

      def environment
        Setup::Environment.python

        check("environment", true, Setup::Environment.venv)
      rescue SetupError => e
        check("environment", false, e.message)
      end

      def served
        welcome = Runtime::Registry.current.welcome
        versions = "dspy-rb #{welcome.package}, DSPy #{welcome.dspy}, Python #{welcome.python}"

        [check("hello", true, versions), check("describe", true, Predict["question -> answer"].instruction)]
      rescue Error => e
        [check("Python", false, e.message)]
      end

      def check(name, passed, detail) = Check.new(name:, passed:, detail:)
    end
  end
end
