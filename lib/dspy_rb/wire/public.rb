# frozen_string_literal: true

module DSPyRb
  module Wire
    # A message the gem names at its top, inspected by that name: DSPyRb::Call, not DSPyRb::Wire::Call.
    module Public
      def inspect
        super.sub(/\A#<DSPyRb::Wire::/, "#<DSPyRb::")
      end
    end
  end
end
