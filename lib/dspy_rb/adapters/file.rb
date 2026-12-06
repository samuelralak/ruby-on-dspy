# frozen_string_literal: true

module DSPyRb
  module Types
    # DSPy's File (dspy/adapters/types/file.py), each constructor DSPy's own, run in Python as called.
    module File
      class << self
        # DSPy's File(source) or its fields: a data URI as text, or a file's bytes as a binary String.
        def [](source = nil, file_data: nil, file_id: nil, filename: nil)
          made("new", "[]", source, file_data:, file_id:, filename:)
        end

        def from_path(file_path, filename: nil, mime_type: nil)
          made("from_path", ".from_path", path: file_path, filename:, mime_type:)
        end

        def from_bytes(file_bytes, filename: nil, mime_type: nil)
          made("from_bytes", ".from_bytes", file_bytes, filename:, mime_type:)
        end

        def from_file_id(file_id, filename: nil)
          made("from_file_id", ".from_file_id", file_id, filename:)
        end

        private

        def made(constructor, call, ...)
          Execution::Step.new.made("File", constructor, "DSPyRb::Types::File#{call}", ...)
        end
      end

      # Each value made is one, as DSPy's own values are of their constructors' class.
      Values::Attachment.include(self)
    end
  end
end
