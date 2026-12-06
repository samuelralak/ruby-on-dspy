# frozen_string_literal: true

require "digest"

module DSPyRb
  module Setup
    # The locked Python environment, and `ruby-on-dspy setup`.
    module Environment
      PROJECT = File.expand_path("../../../python", __dir__)

      # Each optional group of python/pyproject.toml, by the packages it adds, which setup installs only when asked.
      GROUPS = { "data" => %w[datasets math_equivalence] }.freeze

      MUSL = "Alpine and other musl Linux aren't supported; use a glibc Linux such as Debian or Ubuntu"

      class << self
        def root
          DSPyRb.config.environment
        end

        def python_folder
          File.join(root, "python")
        end

        # One per gem folder and lock, as a git commit gets a folder of its own but a path: gem's lock changes in place.
        def venv
          File.join(root, VERSION, key, "venv")
        end

        # A uv placed here beforehand serves offline.
        def uv_path
          File.join(root, "uv", Uv::RELEASE, "uv")
        end

        # Never built at runtime.
        def python
          path = File.join(venv, "bin", "python")

          unless File.executable?(path)
            raise SetupError,
                  "no ruby-on-dspy environment for #{PROJECT} at #{venv}: run `ruby-on-dspy setup` with this bundle " \
                  "(RUBY_ON_DSPY_ENVIRONMENT says where)"
          end

          return path if served == PROJECT

          raise SetupError,
                "the environment at #{venv} serves ruby-on-dspy from #{served || "nowhere"}, not #{PROJECT}: run " \
                "`ruby-on-dspy setup`"
        end

        def setup(out: $stdout, releases: Uv::RELEASES, checksums: Uv::CHECKSUMS, groups: [])
          refuse(groups)
          uv = Uv.found(uv_path) || fetch_uv(releases, checksums, out)

          out.puts("ruby-on-dspy setup: uv #{Uv.version(uv)} at #{uv}")
          run(uv, "python", "install", "--no-bin", PYTHON_VERSION)
          sync(uv, groups)
          File.write(File.join(site_packages, "dspy_rb.pth"), "#{PROJECT}\n")
          out.puts("ruby-on-dspy setup: the environment is at #{venv}, serving ruby-on-dspy from #{PROJECT}")
          Stale.remove(root, built: venv, out:)
        end

        # Whether the environment holds each package `group` adds.
        def installed?(group)
          GROUPS.fetch(group).all? do |package|
            Dir.glob(File.join("lib", "python*", "site-packages", "#{package}-*.dist-info"), base: venv).any?
          end
        end

        private

        # A file gone with its gem folder reads as empty, so the environment is not found and setup is asked for.
        def key
          files = %w[pyproject.toml uv.lock].map { File.join(PROJECT, _1) }
          digests = files.map { File.file?(_1) ? Digest::SHA256.file(_1).hexdigest : "" }

          Digest::SHA256.hexdigest([PROJECT, *digests].join("\0"))[0, 12]
        end

        # Before anything runs: a platform DSPy can't load on, or a group the lock doesn't hold.
        def refuse(groups)
          unknown = groups - GROUPS.keys

          # uv's CPython for musl looks for glibc-named modules, so none of DSPy's compiled packages would load.
          raise SetupError, MUSL if RUBY_PLATFORM.include?("musl")
          raise SetupError, "no group #{unknown.join(", ")}: #{GROUPS.keys.join(", ")} can be added" if unknown.any?
        end

        # Compiled as installed: Python warns of math_equivalence's invalid escape the first time it compiles it.
        def sync(program, groups)
          asked = groups.flat_map { ["--group", _1] }

          run(program, "sync", "--locked", "--no-default-groups", *asked, "--compile-bytecode", "--project", PROJECT)
        end

        def fetch_uv(releases, checksums, out)
          out.puts("ruby-on-dspy setup: no uv #{Uv::RELEASE} or later on the PATH; fetching it from #{releases}")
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

        # Found from the venv, as the root's own path may read as a pattern.
        def site_packages
          found = Dir.glob(File.join("lib", "python*", "site-packages"), base: venv).first

          raise SetupError, "uv made no site-packages under #{venv}" unless found

          File.join(venv, found)
        end

        # The gem folder the environment's dspy_rb.pth names, a guard on the folder the venv's path is keyed by.
        def served
          pth = File.join(site_packages, "dspy_rb.pth")

          File.read(pth).chomp if File.exist?(pth)
        end
      end
    end
  end
end
