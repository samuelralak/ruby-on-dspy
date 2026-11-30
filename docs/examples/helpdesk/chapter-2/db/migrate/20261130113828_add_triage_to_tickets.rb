class AddTriageToTickets < ActiveRecord::Migration[8.1]
  def change
    add_column :tickets, :category, :string
    add_column :tickets, :urgent, :boolean
  end
end
