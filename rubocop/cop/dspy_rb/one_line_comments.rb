# frozen_string_literal: true

module RuboCop
  module Cop
    module DSPyRb
      # Flags a comment that runs onto a second line: a comment is one short line.
      class OneLineComments < Base
        MSG = "Keep a comment to one short line, or let the code say it."

        def on_new_investigation
          own = processed_source.comments.select { own_line?(_1) }

          own.each_cons(2) { |above, comment| add_offense(comment) if comment.loc.line == above.loc.line + 1 }
        end

        private

        # A magic comment is a setting, not a comment.
        def own_line?(comment)
          text = processed_source.lines[comment.loc.line - 1]

          text.lstrip.start_with?("#") unless MagicComment.parse(text).any?
        end
      end
    end
  end
end
