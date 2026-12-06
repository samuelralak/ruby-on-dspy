# frozen_string_literal: true

# Finds the order numbers and products a support ticket mentions.
class ExtractDetails < DSPyRb::Signature
  instructions "Find every order number and product a customer's support ticket mentions, " \
               "in its subject and its body."

  input :subject, String
  input :body, String

  output :order_numbers, DSPyRb::Types::List[String], desc: "Every order number in the subject and the body"
  output :products, DSPyRb::Types::List[String], desc: "Product names, as the customer wrote them"
end
