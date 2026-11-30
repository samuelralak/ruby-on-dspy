class AddDetailsToTickets < ActiveRecord::Migration[8.1]
  def change
    add_column :tickets, :order_numbers, :json
    add_column :tickets, :products, :json
  end
end
