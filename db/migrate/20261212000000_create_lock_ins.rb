# A week someone locks in: a project, a number of hours on it, and shipping it
# by Sunday, for bonus pawns. See app/models/lock_in.rb.
class CreateLockIns < ActiveRecord::Migration[8.1]
  def change
    create_table :lock_ins do |t|
      t.references :user, null: false, foreign_key: true
      t.references :project, foreign_key: { on_delete: :nullify } # deleting it just means it can't be met
      t.date :week_start, null: false # Monday, like the standings
      t.date :locked_on, null: false # their own day they locked in; hours count from here
      t.integer :target_hours, null: false
      t.integer :bonus_pawns, null: false # what it pays if met, kept as it was promised
      t.datetime :settled_at # once the week's over and checked
      t.integer :paid_pawns # bonus_pawns if met, 0 if not
      t.integer :seconds # the hours counted, when settled
      t.timestamps
    end
    add_index :lock_ins, %i[ user_id week_start ], unique: true
    add_index :lock_ins, :settled_at
  end
end
