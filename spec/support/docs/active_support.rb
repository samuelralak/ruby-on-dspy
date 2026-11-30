# frozen_string_literal: true

module Docs
  # Active Support 8.1's current attributes, as much as a page's `Current` uses, for a repo that holds no Rails gem.
  module ActiveSupport
    # A request's attributes, kept on its thread as isolated_execution_state.rb:74 does, so a new thread has none.
    class CurrentAttributes
      KEY = :docs_current_attributes

      class << self
        def attribute(*names)
          names.each do |name|
            define_singleton_method(name) { attributes[name] }

            define_singleton_method(:"#{name}=") { |value| attributes[name] = value }
          end
        end

        # Each attribute given, for the block only, the old values put back after (core_ext/object/with.rb:26-39).
        def set(**given)
          old = given.to_h { |name, _| [name, attributes[name]] }

          attributes.update(given)
          yield self
        ensure
          attributes.update(old)
        end

        private

        def attributes
          all = Thread.current.thread_variable_get(KEY) || Thread.current.thread_variable_set(KEY, {})

          all[self] ||= {}
        end
      end
    end
  end
end
