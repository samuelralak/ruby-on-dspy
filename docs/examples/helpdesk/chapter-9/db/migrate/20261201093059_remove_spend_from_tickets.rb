class RemoveSpendFromTickets < ActiveRecord::Migration[8.1]
  def change
    remove_column :tickets, :model_calls, :integer
    remove_column :tickets, :tokens, :integer
    remove_column :tickets, :cost, :decimal, precision: 10, scale: 6
  end
end
