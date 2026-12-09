# frozen_string_literal: true

order = Order.new(number: "4417", total: 20, contact: { name: "Ana Lima" })

p order
p order.contact.email

begin
  Order.new(number: 4417, total: 20, contact: { name: "Ana Lima" })
rescue Dry::Struct::Error => e
  puts e.message
end
