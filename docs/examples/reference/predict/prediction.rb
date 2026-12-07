# frozen_string_literal: true

result = DSPyRb::Prediction[category: "billing", urgent: true]

p result.category
p result[:urgent]
p result.urgent?
p result.to_h
