# frozen_string_literal: true

module DSPyRb
  # The `ruby-on-dspy setup` and `ruby-on-dspy doctor` commands, which exe/ruby-on-dspy alone loads.
  module CLI
    # sysexits' EX_USAGE.
    USAGE = 64

    class << self
      def run(arguments, out: $stdout, err: $stderr)
        case arguments
        in ["setup"] then setup(out, [])
        in ["setup", "--with", group] if Setup::Environment::GROUPS.key?(group) then setup(out, [group])
        in ["doctor"] then doctor(out)
        else
          err.puts("usage: ruby-on-dspy setup [--with data] | ruby-on-dspy doctor")
          USAGE
        end
      end

      def checks
        [
          uv,
          check("python folder", Dir.exist?(Setup::Environment.python_folder), Setup::Environment.python_folder),
          environment,
          data,
          *served
        ]
      end

      private

      def setup(out, groups)
        Setup::Environment.setup(out:, groups:)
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

        check("uv", false, "none: `ruby-on-dspy setup` fetches uv #{Setup::Uv::RELEASE}")
      end

      def environment
        Setup::Environment.python

        check("environment", true, Setup::Environment.venv)
      rescue SetupError => e
        check("environment", false, e.message)
      end

      # Optional, so it passes either way.
      def data
        return check("data group", true, "installed") if Setup::Environment.installed?("data")

        check("data group", true, "not installed: `ruby-on-dspy setup --with data` adds DSPy's dataset loaders")
      end

      def served
        welcome = Runtime::Registry.current.welcome
        versions = "ruby-on-dspy #{welcome.package}, DSPy #{welcome.dspy}, Python #{welcome.python}"

        [check("hello", true, versions), check("describe", true, Predict["question -> answer"].instruction)]
      rescue Error => e
        [check("Python", false, e.message)]
      end

      def check(name, passed, detail)
        Values::Check.new(name:, passed:, detail:)
      end
    end
  end
end
