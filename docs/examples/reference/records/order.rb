# frozen_string_literal: true

# An order, and the person who placed it.
class Order < DSPyRb::Types::Record
  field :number, String, desc: "The order number, digits only"
  field :total, Float, desc: "In dollars"
  field :contact, Contact
end
