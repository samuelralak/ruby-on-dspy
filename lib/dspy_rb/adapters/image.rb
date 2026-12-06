# frozen_string_literal: true

module DSPyRb
  # DSPy's Image (dspy/adapters/types/image.py), each constructor DSPy's own, run in Python as called.
  module Image
    class << self
      # DSPy's Image(source) or Image(url=): a URL or a data URI as text, or an image's bytes as a binary String.
      def [](source = nil, url: nil)
        made("new", "[]", source, url:)
      end

      def from_path(file_path)
        made("from_path", ".from_path", path: file_path)
      end

      # A keyword left nil keeps DSPy's default: certificates verified, 30 seconds.
      def from_url(url, verify: nil, timeout: nil)
        made("from_url", ".from_url", url, verify:, timeout:)
      end

      private

      def made(constructor, call, ...)
        Execution::Step.new.made("Image", constructor, "DSPyRb::Image#{call}", ...)
      end
    end

    # Each value made is one, as DSPy's own values are of their constructors' class.
    Values::Image.include(self)
  end
end
