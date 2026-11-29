# frozen_string_literal: true

module Support
  # Whether a value holds still all the way down, as the gem's values do.
  module Frozen
    module_function

    # Whether nothing reachable from `value` can be changed in place.
    def through?(value)
      value.frozen? && case value
                       when Hash then value.all? { |key, item| through?(key) && through?(item) }
                       when Array then value.all? { through?(_1) }
                       else true
                       end
    end
  end
end
