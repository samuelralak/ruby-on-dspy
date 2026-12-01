class MoveTicketSpendIntoLedger < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      INSERT INTO ledger_entries
        (ticket_id, work, billed_calls, tokens, cost_nanos, currency, unknown_cost_reason, created_at)
      SELECT id, 'triage and details', model_calls, tokens, CAST(ROUND(cost * 1000000000) AS INTEGER), 'USD',
        CASE WHEN cost IS NULL THEN 'recorded before the ledger, with no reason kept' END,
        created_at
      FROM tickets
      WHERE model_calls IS NOT NULL
    SQL

    execute <<~SQL
      INSERT INTO ledger_entries (ticket_id, work, currency, unknown_cost_reason, created_at)
      SELECT id, 'triage and details', 'USD', 'made before costs were recorded', created_at
      FROM tickets
      WHERE model_calls IS NULL AND category IS NOT NULL
        AND id NOT IN (SELECT ticket_id FROM ledger_entries WHERE work = 'triage and details')
    SQL

    execute <<~SQL
      INSERT INTO ledger_entries (ticket_id, suggested_reply_id, work, currency, unknown_cost_reason, created_at)
      SELECT ticket_id, id, 'suggested reply', 'USD', 'made before costs were recorded', created_at
      FROM suggested_replies
      WHERE id NOT IN (SELECT suggested_reply_id FROM ledger_entries WHERE suggested_reply_id IS NOT NULL)
    SQL

    remove_column :tickets, :model_calls
    remove_column :tickets, :tokens
    remove_column :tickets, :cost
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "a ticket's ledger entries can't be folded back into three columns"
  end
end
