# frozen_string_literal: true

module RuboCop
  module Cop
    module DSPyRb
      # Wants empty lines around blocks, above commented statements and after assignments.
      class EmptyLinesBetweenSteps < Base
        extend AutoCorrector

        BEFORE = "Add an empty line before this block statement."
        AFTER = "Add an empty line after this block statement."
        ASSIGNED = "Add an empty line after these assignments."
        COMMENTED = "Add an empty line above this statement's comment."
        CONTROL = %i[if case case_match while until for kwbegin].freeze
        BLOCKS = %i[block numblock itblock].freeze
        ASSIGNMENTS = %i[lvasgn ivasgn cvasgn gvasgn casgn masgn op_asgn or_asgn and_asgn].freeze

        def on_begin(node)
          check(node.children)
        end

        def on_kwbegin(node)
          check(node.children)
        end

        private

        def check(statements)
          statements.each_cons(2) do |first, second|
            gap = start_line(second) - last_line(first)

            next unless gap == 1

            message, line = verdict(first, second)

            next unless message

            add_offense(line_range(line), message:) do |corrector|
              corrector.insert_after(processed_source.buffer.line_range(last_line(first)), "\n")
            end
          end
        end

        def verdict(first, second)
          if block_statement?(second)
            [BEFORE, second.first_line]
          elsif block_statement?(first)
            [AFTER, first.last_line]
          elsif commented?(second)
            [COMMENTED, start_line(second)]
          elsif local_assignment?(first) && !local_assignment?(second)
            [ASSIGNED, first.first_line]
          end
        end

        def block_statement?(node)
          return multiline_value?(node) if ASSIGNMENTS.include?(node.type)

          block?(node) || (node.multiline? && (control?(node) || chained_block?(node)))
        end

        # An assignment counts as a block statement only when its value spans lines.
        def multiline_value?(node)
          value = node.children.last

          node.multiline? && value.is_a?(::RuboCop::AST::Node) && (control?(value) || block?(value))
        end

        def control?(node)
          return false unless CONTROL.include?(node.type)

          !(node.respond_to?(:modifier_form?) && node.modifier_form?) && !(node.if_type? && node.ternary?)
        end

        def block?(node)
          BLOCKS.include?(node.type)
        end

        def chained_block?(node)
          while node&.call_type?
            node = node.receiver

            return true if node && block?(node)
          end

          false
        end

        def local_assignment?(node)
          case node.type
          when :lvasgn then true
          when :masgn then node.children.first.children.all? { _1.lvasgn_type? || _1.splat_type? }
          when :op_asgn, :or_asgn, :and_asgn then node.children.first.lvasgn_type?
          else false
          end
        end

        # A commented statement stands apart from the one before it, so it reads with its reason.
        def commented?(node)
          start_line(node) < node.first_line
        end

        # A comment directly above a statement goes with it, so the empty line goes above the comment.
        def start_line(node)
          line = node.first_line

          line -= 1 while line > 1 && processed_source.lines[line - 2].strip.start_with?("#")
          line
        end

        def last_line(node)
          heredocs = node.each_node(:str, :dstr, :xstr).select(&:heredoc?)

          [node.last_line, *heredocs.map { _1.loc.heredoc_end.line }].max
        end

        def line_range(line)
          range = processed_source.buffer.line_range(line)

          range.adjust(begin_pos: range.source[/\A\s*/].size)
        end
      end
    end
  end
end
