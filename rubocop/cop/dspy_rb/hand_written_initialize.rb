# frozen_string_literal: true

module RuboCop
  module Cop
    module DSPyRb
      # Flags a hand-written `initialize` where the gem builds objects with dry-rb instead.
      class HandWrittenInitialize < Base
        DRY = "Do not write `initialize` in a class that extends Dry::Initializer: declare state as `param` or " \
              "`option` defaults, and derive values with methods."
        PLAIN = "Do not write `initialize` outside an exception class: use Dry::Initializer's `param` and `option` " \
                "defaults, a method, or a Dry::Struct."

        def_node_matcher :extends_dry_initializer?, "(send nil? :extend (const (const {nil? cbase} :Dry) :Initializer))"

        def on_def(node)
          return unless node.method?(:initialize)

          owner = node.each_ancestor(:class).first

          return unless owner

          if dry?(owner)
            add_offense(node, message: DRY)
          elsif in_lib? && !exception?(owner)
            add_offense(node, message: PLAIN)
          end
        end

        private

        def dry?(owner)
          body = owner.body
          statements = body&.begin_type? ? body.children : [body]

          statements.any? { |statement| extends_dry_initializer?(statement) }
        end

        # Exception takes its message as it is made.
        def exception?(owner)
          parent = owner.parent_class

          parent&.const_type? && parent.const_name.match?(/(Error|Exception)\z/)
        end

        def in_lib?
          processed_source.file_path.to_s.split(File::SEPARATOR).include?("lib")
        end
      end
    end
  end
end
