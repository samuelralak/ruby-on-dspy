# frozen_string_literal: true

# Looks up an order's status by its number.
class OrderStatus < DSPyRb::Tool
  STATUSES = { "4417" => "shipped", "5521" => "delivered" }.freeze

  desc "Look up an order's status by its number."
  arg :order_number, String, desc: "The order number, digits only"

  def call(order_number:)
    STATUSES.fetch(order_number) { raise ArgumentError, "unknown order #{order_number}" }
  end
end
