# frozen_string_literal: true

module Conformance
  # What every page's translation shares: what it shows its reader, and the files conformance:fetch downloaded.
  module Translation
    # Its outcomes as JSON, and each error a block raised: each block's method in page order, a block that raises shown
    # by its error's class, as a notebook shows a cell's and runs the next, then each outcome's method.
    def self.read(kase)
      translation = kase.translation.new
      errors = Docs.chain(kase).filter_map { translation.ran(_1) }
      outcomes = kase.outcomes.to_h { [_1, Seen.of(translation.public_send(_1))] }

      [JSON.parse(JSON.generate(outcomes)), errors]
    end

    # Runs one block, giving back what it raised, which it shows by its class.
    def ran(block)
      public_send(Docs.method_for(block))
      nil
    rescue StandardError => e
      show({ "raised" => e.class.name })
      e
    end

    # As Python's print or a displayed value shows them.
    def show(*values)
      shown.concat(values)
      nil
    end

    def shown
      @shown ||= []
    end

    def fetched(name)
      File.join(Fixtures.files, name)
    end
  end
end
