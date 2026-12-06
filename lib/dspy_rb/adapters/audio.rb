# frozen_string_literal: true

module DSPyRb
  # DSPy's Audio (dspy/adapters/types/audio.py), each constructor DSPy's own, run in Python as called.
  module Audio
    class << self
      # DSPy's Audio(source) or its fields: a data URI, bytes as a binary String, or samples as an Array.
      def [](source = nil, data: nil, audio_format: nil, sampling_rate: nil, dtype: nil)
        place = "DSPyRb::Audio[]"

        unless source.is_a?(::Array)
          raise Error, "#{place} takes sampling_rate and dtype for samples as an Array alone" if sampling_rate || dtype

          return made("new", place, source, data:, audio_format:)
        end

        bytes, samples = packed(source, dtype, nil, place)

        # DSPy refuses data given beside samples (dspy/adapters/types/audio.py:50-51).
        made("new", place, bytes, samples:, data:, sampling_rate:, audio_format:)
      end

      def from_path(file_path)
        made("from_path", "DSPyRb::Audio.from_path", path: file_path)
      end

      # A keyword left nil keeps DSPy's default: certificates verified, 30 seconds.
      def from_url(url, verify: nil, timeout: nil)
        made("from_url", "DSPyRb::Audio.from_url", url, verify:, timeout:)
      end

      # Samples as an Array of numbers or of frames, or packed in a binary String with their dtype and channels.
      def from_array(samples, sampling_rate:, format: nil, dtype: nil, channels: nil)
        place = "DSPyRb::Audio.from_array"
        bytes, samples = packed(samples, dtype, channels, place)

        made("from_array", place, bytes, samples:, sampling_rate:, format:)
      end

      private

      def made(constructor, place, ...)
        Execution::Step.new.made("Audio", constructor, place, ...)
      end

      # The bytes numpy reads, and how; a String's bytes as given, as Numo's to_binary and pack give them.
      def packed(samples, dtype, channels, place)
        return array(samples, dtype, channels, place) if samples.is_a?(::Array)

        unless samples.is_a?(::String) && samples.encoding != Encoding::UTF_8
          raise Error, "#{place} takes samples as an Array, or packed in a binary String"
        end

        [samples.b, taken(dtype, channels || 1, place)]
      end

      # Mono as numbers, else frames of one width, each packed as numpy holds the same Python list.
      def array(samples, dtype, channels, place)
        raise Error, "#{place} takes channels for a packed String alone: an Array's frames give its own" if channels

        width = samples.first.size if samples.first.is_a?(::Array)
        flat = width ? framed(samples, width, place) : samples
        samples = taken(dtype || guessed(flat, place), width || 1, place)

        [exact(flat, samples, place), samples]
      end

      # Frames as soundfile reads rows (soundfile.py:369-378), so each of one width.
      def framed(samples, width, place)
        return samples.flatten(1) if width.positive? && samples.all? { _1.is_a?(::Array) && _1.size == width }

        raise Error, "#{place} takes frames as Arrays of one width, at least 1"
      end

      # numpy's dtype for the same list: int64 when every item is an Integer, which soundfile refuses, else float64.
      def guessed(flat, place)
        return "float64" if flat.empty? || !flat.all?(::Integer)

        raise Error, "#{place} takes Integer samples with dtype: \"int16\" or \"int32\""
      end

      def taken(dtype, channels, place)
        Wire::Departure.taken(Wire::Samples, { dtype:, channels: }.compact, place)
      end

      # A value packing changes, a Float truncated or an Integer wrapped, refused as numpy's same_value cast refuses it.
      def exact(flat, samples, place)
        directive = Wire::Samples::PACKS.fetch(samples.dtype)
        bytes = flat.pack(directive)

        return bytes if samples.dtype.start_with?("float") || bytes.unpack(directive) == flat

        raise Error, "#{place} takes #{samples.dtype} samples as Integers it holds"
      rescue TypeError, RangeError
        raise Error, "#{place} takes samples as Integers and Floats"
      end
    end

    # Each value made is one, as DSPy's own values are of their constructors' class.
    Values::Audio.include(self)
  end
end
