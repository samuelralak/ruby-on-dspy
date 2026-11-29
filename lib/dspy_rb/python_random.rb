# frozen_string_literal: true

module DSPyRb
  # Python's random.Random(seed), so a shuffle or a sample of Ruby rows comes in Python's own order: PythonRandom[0].
  class PythonRandom
    extend Dry::Initializer

    param :seed, Wire::Types::Strict::Integer, reader: :private

    def self.[](seed)
      raise Error, "PythonRandom takes an Integer seed, not #{Error.class_of(seed)}" unless seed.is_a?(::Integer)

      new(seed)
    end

    # random.Random(seed).shuffle's order, as a new Array; each call starts from a fresh Random(seed).
    def shuffle(rows)
      Execution::Rows.new.permute(rows, "shuffle", seed:).first
    end

    # random.Random(seed).sample(rows, k) for `count` as k, from a fresh Random(seed); a count the rows cannot give is
    # Python's own to refuse.
    def sample(rows, count)
      unless count.is_a?(::Integer)
        raise Error, "PythonRandom#sample takes an Integer count, not #{Error.class_of(count)}"
      end

      Execution::Rows.new.permute(rows, "sample", seed:, k: count).first
    end
  end
end
