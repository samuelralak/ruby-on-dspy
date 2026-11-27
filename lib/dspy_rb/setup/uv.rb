# frozen_string_literal: true

require "digest"
require "fileutils"
require "net/http"
require "open-uri"
require "open3"
require "openssl"
require "timeout"
require "rbconfig"
require "rubygems/package"
require "stringio"
require "zlib"

module DSPyRb
  module Setup
    # The uv that builds the environment; the user's own install is never touched.
    module Uv
      RELEASE = "0.9.5"

      # uv's installation docs, GitHub Releases.
      RELEASES = "https://github.com/astral-sh/uv/releases/download"

      # Each archive's SHA-256, pinned with the gem, so a release asset replaced since is refused. Read from each
      # archive as fetched on 2026-11-27, which matched its published .sha256, and the macOS arm64 one matched a uv
      # installed from that release in 2025.
      CHECKSUMS = {
        "aarch64-apple-darwin" => "dc098ff224d78ed418e121fd374f655949d2c7031a70f6f6604eaf016a130433",
        "x86_64-apple-darwin" => "58b1d4a25aa8ff99147c2550b33dcf730207fe7e0f9a0d5d36a1bbf36b845aca",
        "aarch64-unknown-linux-gnu" => "9db0c2f6683099f86bfeea47f4134e915f382512278de95b2a0e625957594ff3",
        "x86_64-unknown-linux-gnu" => "2cf10babba653310606f8b49876cfb679928669e7ddaa1fb41fb00ce73e64f66",
        "aarch64-unknown-linux-musl" => "42b9b83933a289fe9c0e48f4973dee49ce0dfb95e19ea0b525ca0dbca3bce71f",
        "x86_64-unknown-linux-musl" => "3665ffb6c429c31ad6c778ac0489b7746e691acf025cf530b3510b2f9b1660ff"
      }.freeze
      OPEN_TIMEOUT = 30
      READ_TIMEOUT = 120

      # What a fetch can fail with short of an answer: DNS, a refused or reset connection, TLS, a timeout.
      UNREACHED = [
        SocketError,
        SystemCallError,
        IOError,
        Timeout::Error,
        OpenSSL::SSL::SSLError,
        Net::ProtocolError,
        OpenURI::HTTPRedirect
      ].freeze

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

        def fetch(releases, into:, checksums: CHECKSUMS)
          pinned = checksums.fetch(target) { raise SetupError, "dspy-rb pins no uv #{RELEASE} binary for #{target}" }
          archive = "#{releases}/#{RELEASE}/uv-#{target}.tar.gz"
          tarball = download(archive)

          unless Digest::SHA256.hexdigest(tarball) == pinned
            raise SetupError, "#{archive} is not the uv #{RELEASE} this gem pins: its checksum differs"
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
        rescue *UNREACHED => e
          raise SetupError, "#{url} could not be fetched (#{e.class}: #{e.message})"
        end

        def unpack(tarball, name)
          entry = Gem::Package::TarReader.new(Zlib::GzipReader.new(StringIO.new(tarball))).find { _1.full_name == name }

          raise SetupError, "the uv archive holds no #{name}" unless entry

          entry.read
        rescue Zlib::Error, Gem::Package::Error, EOFError => e
          raise SetupError, "the uv archive cannot be read (#{e.class}: #{e.message})"
        end

        # Written beside its place, then renamed into it, so a failed fetch leaves no half binary.
        def install(binary, path)
          FileUtils.mkdir_p(File.dirname(path))
          File.binwrite("#{path}.partial", binary)
          File.chmod(0o755, "#{path}.partial")
          File.rename("#{path}.partial", path)
          path
        rescue SystemCallError => e
          raise SetupError, "uv could not be placed at #{path} (#{e.class}: #{e.message})"
        end
      end
    end
  end
end
