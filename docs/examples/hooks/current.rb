# frozen_string_literal: true

# The account the current request is for, kept on the request's thread.
module Current
  def self.account
    Thread.current[:account]
  end

  def self.with_account(account)
    outer = Thread.current[:account]

    Thread.current[:account] = account
    yield
  ensure
    Thread.current[:account] = outer
  end
end
