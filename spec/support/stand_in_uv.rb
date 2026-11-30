# frozen_string_literal: true

require "digest"
require "fileutils"
require "rubygems/package"
require "stringio"
require "zlib"

module Support
  # A stand-in for uv and its GitHub releases, so setup runs with no network and no real uv.
  module StandInUv
    module_function

    # Records each call with the environment setup passes, builds what sync would, and fails STAND_IN_UV_FAILS.
    def script(version = DSPyRb::Setup::Uv::RELEASE)
      <<~SH
        #!/bin/sh
        if [ "$1" = "--version" ]; then echo "uv #{version} (stand-in)"; exit 0; fi
        echo "$* | $UV_PROJECT_ENVIRONMENT | $UV_PYTHON_INSTALL_DIR | $UV_PYTHON_PREFERENCE" >> "$(dirname "$0")/calls.log"
        if [ "$1" = "$STAND_IN_UV_FAILS" ]; then exit 1; fi
        if [ "$1" = "sync" ]; then
          mkdir -p "$UV_PROJECT_ENVIRONMENT/lib/python3.12/site-packages" "$UV_PROJECT_ENVIRONMENT/bin"
          ln -sf /bin/sh "$UV_PROJECT_ENVIRONMENT/bin/python"
        fi
      SH
    end

    def place(path, version = DSPyRb::Setup::Uv::RELEASE)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, script(version))
      File.chmod(0o755, path)
      path
    end

    def calls(program)
      File.readlines(File.join(File.dirname(program), "calls.log"), chomp: true)
    end

    def target
      DSPyRb::Setup::Uv.send(:target)
    end

    # This machine's archive with its .sha256 beside it, as uv publishes them; the checksums that pin it.
    def release(root, binary: true, archive: tarball(binary))
      folder = File.join(root, DSPyRb::Setup::Uv::RELEASE)
      checksum = Digest::SHA256.hexdigest(archive)

      FileUtils.mkdir_p(folder)
      File.binwrite(File.join(folder, "uv-#{target}.tar.gz"), archive)
      File.write(File.join(folder, "uv-#{target}.tar.gz.sha256"), "#{checksum}  uv-#{target}.tar.gz\n")
      { target => checksum }
    end

    def tarball(binary)
      io = StringIO.new
      gzip = Zlib::GzipWriter.new(io)

      Gem::Package::TarWriter.new(gzip) do |tar|
        tar.add_file_simple("uv-#{target}/uv", 0o755, script.bytesize) { _1.write(script) } if binary

        tar.add_file_simple("uv-#{target}/uvx", 0o755, 0) { nil }
      end

      gzip.close
      io.string
    end

    # Serves `root` on 127.0.0.1 for the block, then stops the server by its pid.
    def serving(root)
      reader, writer = IO.pipe
      server = %w[-I -u -m http.server 0 --bind 127.0.0.1 --directory]
      pid = Process.spawn(DSPyRb::Setup::Environment.python, *server, root, out: writer, err: File::NULL)

      writer.close
      yield "http://127.0.0.1:#{Support.line(reader)[/port (\d+)/, 1]}"
    ensure
      if pid
        Process.kill("TERM", pid)
        Support.exited(pid)
      end
    end
  end
end
