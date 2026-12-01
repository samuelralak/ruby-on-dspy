# frozen_string_literal: true

account = Account.find_by!(name: "Acme")

Current.set(account:) do
  p Thread.new { Current.account }.value
end
