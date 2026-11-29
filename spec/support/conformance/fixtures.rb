# frozen_string_literal: true

require "open-uri"

module Conformance
  # The files the cases read, downloaded once by conformance:fetch into a folder never committed, since several of the
  # docs' datasets' licences forbid redistribution.
  module Fixtures
    FOLDER = ENV.fetch("DSPY_RB_CONFORMANCE_DATA", File.join(Support::ROOT, "tmp", "conformance"))

    # Hugging Face's datasets offline on both sides, as each run is.
    HUGGING_FACE = Support::HUGGING_FACE.merge("HF_DATASETS_OFFLINE" => "1").freeze

    class << self
      def files
        File.join(FOLDER, "files")
      end

      # The files a case reads that no fetch has downloaded.
      def missing(kase)
        kase.data.map { file_name(_1) }.reject { File.exist?(File.join(files, _1)) }
      end

      # Each URL's file, once: one fetched already is kept, and one cut short is never taken for fetched.
      def fetch(urls)
        FileUtils.mkdir_p(files)

        urls.each do |url|
          path = File.join(files, file_name(url))

          next if File.exist?(path)

          File.binwrite("#{path}.partial", URI(url).open(open_timeout: 30, read_timeout: 600, &:read))
          File.rename("#{path}.partial", path)
        end
      end

      private

      def file_name(url)
        File.basename(URI(url).path)
      end
    end
  end
end
