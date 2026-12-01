# frozen_string_literal: true

# The account of the request a thread serves.
module RequestAccount
  def self.current
    Thread.current[:request_account]
  end

  def self.with(account)
    outer = current

    Thread.current[:request_account] = account
    yield
  ensure
    Thread.current[:request_account] = outer
  end
end
