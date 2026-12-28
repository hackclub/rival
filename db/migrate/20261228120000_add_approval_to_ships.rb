# Approving a ship: the time it was approved for, the pawns it paid (once), and
# its record on Airtable for Hack Club's Unified database (see Unified).
class AddApprovalToShips < ActiveRecord::Migration[8.1]
  def change
    change_table :ships, bulk: true do |t|
      t.integer :approved_seconds
      t.text :approved_time_note # why it's less than what was left after fraud review
      t.string :airtable_record_id
      t.datetime :airtable_synced_at
      t.datetime :airtable_submitted_at # ticked for Unified
    end

    # One payout per ship, whatever happens: the database refuses a second.
    add_reference :pawn_transactions, :ship, foreign_key: { on_delete: :nullify }, index: { unique: true }
  end
end
