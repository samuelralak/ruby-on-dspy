# frozen_string_literal: true

require "digest"
require "fileutils"
require "open-uri"
require "open3"
require "rbconfig"
require "rubygems/package"
require "stringio"
require "zlib"

module DSPyRb
  module Setup
    # The uv that builds the environment; the user's own install is never touched.
    module Uv
      RELEASE = "0.9.5"
      # uv's installation docs, GitHub Releases: each binary has its .sha256 beside it.
      RELEASES = "https://github.com/astral-sh/uv/releases/download"
      OPEN_TIMEOUT = 30
      READ_TIMEOUT = 120

      class << self
        def found(managed)
          on_path = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "uv") }.find { File.executable?(_1) }
          version = on_path && version(on_path)

          return on_path if version && Gem::Version.new(version) >= Gem::Version.new(RELEASE)

          managed if File.executable?(managed)
        end

        def version(program)
          output, status = Open3.capture2(program, "--version")

          output[/\d+\.\d+\.\d+/] if status.success?
        end

        def fetch(releases, into:)
          archive = "#{releases}/#{RELEASE}/uv-#{target}.tar.gz"
          tarball = download(archive)
          published = download("#{archive}.sha256")[/\A\h{64}/]

          if Digest::SHA256.hexdigest(tarball) != published
            raise SetupError,
                  "#{archive} does not match its published checksum"
          end

          install(unpack(tarball, "uv-#{target}/uv"), into)
        end

        private

        def target
          cpu = RbConfig::CONFIG["host_cpu"].sub(/\Aarm64\z/, "aarch64")

          case RbConfig::CONFIG["host_os"]
          when /darwin/ then "#{cpu}-apple-darwin"
          when /linux/ then "#{cpu}-unknown-linux-#{Dir.glob("/lib/ld-musl-*").empty? ? "gnu" : "musl"}"
          else raise SetupError, "uv publishes no binary dspy-rb can use on #{RbConfig::CONFIG["host_os"]}"
          end
        end

        # open-uri follows GitHub's redirects to where a release's files are kept.
        def download(url)
          URI(url).open(open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT, &:read)
        rescue OpenURI::HTTPError => e
          raise SetupError, "#{url} answered #{e.message}"
        end

        def unpack(tarball, name)
          entry = Gem::Package::TarReader.new(Zlib::GzipReader.new(StringIO.new(tarball))).find { _1.full_name == name }

          raise SetupError, "the uv archive holds no #{name}" unless entry

          entry.read
        end

        # Written beside its place, then renamed into it, so a failed fetch leaves no half binary.
        def install(binary, path)
          FileUtils.mkdir_p(File.dirname(path))
          File.binwrite("#{path}.partial", binary)
          File.chmod(0o755, "#{path}.partial")
          File.rename("#{path}.partial", path)
          path
        end
      end
    end
  end
end
