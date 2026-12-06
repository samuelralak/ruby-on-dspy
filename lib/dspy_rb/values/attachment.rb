# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's File, named apart from Ruby's: a data URI, a provider's file id, a filename (adapters/types/file.py:38-40).
    class Attachment < Media
      attribute :file_data, Text.optional.default(nil)
      attribute :file_id, Text.optional.default(nil)
      attribute :filename, Text.optional.default(nil)

      # DSPy's repr, its data by length alone (file.py:101-118), key-like text hidden.
      def inspect
        shown = [data_shown, ("file_id='#{file_id}'" if file_id), ("filename='#{filename}'" if filename)].compact

        Secrets.hidden("File(#{shown.join(", ")})")
      end

      private

      def data_shown
        return if file_data.nil?
        return "file_data=<DATA(#{file_data.size} chars)>" unless file_data.start_with?("data:")

        payload = file_data.include?("base64,") ? file_data.split("base64,", -1)[1] : file_data

        "file_data=<DATA_URI(#{file_data.split(/[;:]/)[1]}, #{payload.size} chars)>"
      end
    end
  end
end
