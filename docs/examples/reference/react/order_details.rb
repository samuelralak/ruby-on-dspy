# frozen_string_literal: true

# Gives an order's status in a Hash.
class OrderDetails < OrderStatus
  def call(order_number:)
    { order_number:, status: super }
  end
end
