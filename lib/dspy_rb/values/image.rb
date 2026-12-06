# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's Image: a data URI or a remote URL (adapters/types/image.py:25-26).
    class Image < Media
      attribute :url, Text

      # DSPy's repr, its base64 by length alone (image.py:136-141), key-like text hidden.
      def inspect
        return Secrets.hidden("Image(url='#{url}')") unless url.include?("base64")

        kind = url.split(";").first.split("/").last
        size = url.split("base64,", -1)[1].to_s.size

        Secrets.hidden("Image(url=data:image/#{kind};base64,<IMAGE_BASE_64_ENCODED(#{size})>)")
      end

      # The bytes DSPy's to_pil opens: b64decode drops what is outside base64's alphabet (image.py:129).
      def to_blob
        embedded.last.delete("^A-Za-z0-9+/=").unpack1("m0")
      rescue ArgumentError
        raise Error, "DSPyRb::Types::Image#to_blob needs whole base64: this image's is malformed"
      end

      # The media type its data URI names.
      def media_type
        embedded.first
      end

      private

      # Read as DSPy's split_data_uri reads it, with its message (adapters/types/base_type.py:201-208).
      def embedded
        unless url.start_with?("data:")
          raise Error, "DSPyRb::Types::Image needs an embedded base64 image, not a URL: #{Secrets.hidden(url[0, 100])}"
        end

        head, separator, payload = url.delete_prefix("data:").partition(",")

        if separator.empty? || !head.end_with?(";base64") || payload.empty?
          raise Error, "A data URI must look like data:<media-type>;base64,<payload>"
        end

        [head.delete_suffix(";base64"), payload]
      end
    end
  end
end
