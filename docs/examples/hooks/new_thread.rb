# frozen_string_literal: true

Current.with_account("Acme") do
  p Thread.new { Current.account }.value
end
