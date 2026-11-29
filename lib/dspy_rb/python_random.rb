# frozen_string_literal: true

module DSPyRb
  # Python's random.Random(seed), so a shuffle or a sample of Ruby rows comes in Python's own order: PythonRandom[0].
  class PythonRandom
    extend Dry::Initializer

    # Python's seed, refused alike by `new` and `[]`.
    param :seed, proc { |given| seeded(given) }, reader: :private

    def self.[](seed)
      new(seed)
    end

    # An Integer, any other refused by its class alone.
    def self.seeded(given)
      return given if given.is_a?(::Integer)

      raise Error, "PythonRandom takes an Integer seed, not #{Error.class_of(given)}"
    end

    private_class_method :seeded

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
