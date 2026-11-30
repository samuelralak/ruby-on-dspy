# frozen_string_literal: true

# Looks up the status of one of the current account's orders.
class OrderStatus < DSPyRb::Tool
  ORDERS = { "acme" => { "8817" => "Shipped on Monday" } }.freeze

  desc "Look up the status of an order."
  arg :number, String

  def call(number:)
    ORDERS.fetch(Current.account).fetch(number, "No such order")
  end
end
