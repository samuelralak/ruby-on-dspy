# frozen_string_literal: true

# The current request's state, such as the account it's for.
class Current < ActiveSupport::CurrentAttributes
  attribute :account
end
