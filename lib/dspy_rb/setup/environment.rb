# frozen_string_literal: true

module DSPyRb
  module Setup
    # The locked Python environment, and `dspy-rb setup`.
    module Environment
      PROJECT = File.expand_path("../../../python", __dir__)

      class << self
        def root = DSPyRb.config.environment

        def python_folder = File.join(root, "python")

        def venv = File.join(root, VERSION, "venv")

        # A uv placed here beforehand serves offline.
        def uv_path = File.join(root, "uv", Uv::RELEASE, "uv")

        # Never built at runtime.
        def python
          path = File.join(venv, "bin", "python")

          unless File.executable?(path)
            raise SetupError, "no dspy-rb environment at #{venv}: run `dspy-rb setup` (DSPY_RB_ENVIRONMENT says where)"
          end

          return path if served == PROJECT

          raise SetupError,
                "the environment at #{venv} serves dspy-rb from #{served || "nowhere"}, not #{PROJECT}: run " \
                "`dspy-rb setup`"
        end

        def setup(out: $stdout, releases: Uv::RELEASES, checksums: Uv::CHECKSUMS)
          uv = Uv.found(uv_path) || fetch_uv(releases, checksums, out)

          out.puts("dspy-rb setup: uv #{Uv.version(uv)} at #{uv}")
          run(uv, "python", "install", "--no-bin", PYTHON_VERSION)
          run(uv, "sync", "--locked", "--no-dev", "--project", PROJECT)
          File.write(File.join(site_packages, "dspy_rb.pth"), "#{PROJECT}\n")
          out.puts("dspy-rb setup: the environment is at #{venv}")
        end

        private

        def fetch_uv(releases, checksums, out)
          out.puts("dspy-rb setup: no uv #{Uv::RELEASE} or later on the PATH; fetching it from #{releases}")
          Uv.fetch(releases, into: uv_path, checksums:)
        end

        def run(program, *arguments)
          environment = {
            "UV_PROJECT_ENVIRONMENT" => venv,
            "UV_PYTHON_INSTALL_DIR" => python_folder,
            # A managed CPython: the default would link the environment to whatever Python the machine has.
            "UV_PYTHON_PREFERENCE" => "only-managed"
          }

          return if system(environment, program, *arguments)

          raise SetupError, "`uv #{arguments.join(" ")}` failed; its output above says why"
        end

        def site_packages
          Dir.glob(File.join(venv, "lib", "python*", "site-packages")).first ||
            raise(SetupError, "uv made no site-packages under #{venv}")
        end

        # The gem folder the environment's dspy_rb.pth names, which moves when the gem runs from another path.
        def served
          pth = File.join(site_packages, "dspy_rb.pth")

          File.read(pth).chomp if File.exist?(pth)
        end
      end
    end
  end
end
