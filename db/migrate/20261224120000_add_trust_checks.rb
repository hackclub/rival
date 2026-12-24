# Flags on a ship for its reviewer (the first: Hackatime's trust level), and
# when Hackatime was last asked how far it trusts someone.
class AddTrustChecks < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :hackatime_trust_checked_at, :datetime

    create_table :ship_flags do |t|
      t.references :ship, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :kind, null: false
      t.string :severity, null: false
      t.string :title, null: false
      t.references :dismissed_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :dismissed_at
      t.text :dismiss_reason
      t.timestamps
      t.index %i[ ship_id kind ], unique: true
    end
  end
end
