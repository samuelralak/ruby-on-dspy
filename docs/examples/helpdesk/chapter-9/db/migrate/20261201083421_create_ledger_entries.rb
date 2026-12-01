class CreateLedgerEntries < ActiveRecord::Migration[8.1]
  def change
    create_table :ledger_entries do |t|
      t.references :ticket, null: false, foreign_key: false
      t.references :suggested_reply, foreign_key: false, index: { unique: true }
      t.string :work, null: false
      t.integer :billed_calls
      t.integer :cached_calls
      t.integer :tokens
      t.bigint :cost_nanos
      t.string :currency, null: false, default: "USD"
      t.string :unknown_cost_reason
      t.datetime :created_at, null: false
    end

    add_index :ledger_entries, :ticket_id,
      unique: true,
      where: "work = 'triage and details'",
      name: "index_ledger_entries_on_one_triage_per_ticket"
  end
end
