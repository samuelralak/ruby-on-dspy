# frozen_string_literal: true

desk = TicketDesk.new
shorter = desk.with_instructions("details" => "List the order numbers and products in the ticket.")

p desk.named_predictors.map(&:first)
p desk.instructions
p shorter.instructions["details"]
