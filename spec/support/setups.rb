# frozen_string_literal: true

module Support
  # An environment root of the example's own, with the machine's uv off the PATH.
  module Setups
    def root
      @root ||= Dir.mktmpdir
    end

    def managed_uv
      File.join(root, "uv", DSPyRb::Setup::Uv::RELEASE, "uv")
    end

    def releases
      File.join(root, "releases")
    end

    def venv
      isolated { DSPyRb::Setup::Environment.venv }
    end

    def with_path(*directories)
      saved = ENV.fetch("PATH")

      ENV["PATH"] = [*directories, "/usr/bin", "/bin"].join(File::PATH_SEPARATOR)
      yield
    ensure
      ENV["PATH"] = saved
    end

    # The environment's root moved, and the real uv off the PATH, for the block only.
    def isolated(&)
      saved = DSPyRb.config.environment

      DSPyRb.config.environment = root
      with_path(&)
    ensure
      DSPyRb.config.environment = saved
    end

    def self.included(group)
      group.after { FileUtils.rm_rf(root) }
    end
  end
end
