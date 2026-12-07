# frozen_string_literal: true

module DSPyRb
  module Values
    # A value the gem names at its top, inspected by that name: DSPyRb::Spend, not DSPyRb::Values::Spend.
    module Public
      def inspect
        super.sub(/\A#<DSPyRb::Values::/, "#<DSPyRb::")
      end
    end
  end
end
