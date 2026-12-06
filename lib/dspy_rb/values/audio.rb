# frozen_string_literal: true

module DSPyRb
  module Values
    # DSPy's Audio: base64 data and its format (adapters/types/audio.py:38-39).
    class Audio < Media
      attribute :data, Text
      attribute :audio_format, Text

      # DSPy's repr, its base64 by length alone (audio.py:161-163), key-like text hidden.
      def inspect
        Secrets.hidden("Audio(data=<AUDIO_BASE_64_ENCODED(#{data.size})>, audio_format='#{audio_format}')")
      end
    end
  end
end
