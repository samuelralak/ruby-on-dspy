# frozen_string_literal: true

module DSPyRb
  # Python's random.Random(seed), so a shuffle or a sample of Ruby rows comes in Python's own order: PythonRandom[0].
  class PythonRandom
    extend Dry::Initializer

    param :seed, Wire::Types::Strict::Integer, reader: :private

    def self.[](seed)
      new(seed)
    end

    # random.Random(seed).shuffle's order, as a new Array; each call starts from a fresh Random(seed).
    def shuffle(rows)
      Execution::Rows.new.permute(rows, "shuffle", seed:).first
    end

    # random.Random(seed).sample(rows, k), from a fresh Random(seed).
    def sample(rows, k)
      Execution::Rows.new.permute(rows, "sample", seed:, k:).first
    end
  end
end
