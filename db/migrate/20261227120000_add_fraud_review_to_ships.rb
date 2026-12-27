# What the Fraud Squad said about a ship, from Telescreen (see Telescreen).
class AddFraudReviewToShips < ActiveRecord::Migration[8.1]
  def change
    change_table :ships, bulk: true do |t|
      t.string :telescreen_project_id # theirs, once they've taken it
      t.datetime :fraud_sent_at
      t.string :fraud_result # Ship::FRAUD_RESULTS
      t.integer :fraud_deduction_seconds # nil: none given
      t.text :fraud_note
      t.datetime :fraud_decided_at
      t.datetime :fraud_checked_at # when what we last applied was read
    end
    add_index :ships, :telescreen_project_id, unique: true
  end
end
