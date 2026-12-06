# frozen_string_literal: true

# Gives an order's status in a Prediction.
class OrderPrediction < OrderStatus
  def call(order_number:)
    DSPyRb::Prediction[order_number:, status: super]
  end
end
