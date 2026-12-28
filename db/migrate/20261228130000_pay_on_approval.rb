# Lock-ins pay when their ship is approved, and the minutes left over from one
# ship count toward the next one's pawns.
class PayOnApproval < ActiveRecord::Migration[8.1]
  def up
    # Lock-ins made before this keep the rules they were made under (paid when
    # their week settles): false for every row there is, true from now on.
    add_column :lock_ins, :pays_on_approval, :boolean, null: false, default: false
    change_column_default :lock_ins, :pays_on_approval, from: false, to: true

    add_column :users, :pawn_seconds_carry, :integer, null: false, default: 0
    add_column :ships, :hour_pawns, :integer
    # Already approved ships were paid by rounding, and stay as they were paid.
    execute <<~SQL
      UPDATE ships SET hour_pawns = ROUND(approved_seconds / 3600.0)
      WHERE status = 'approved' AND approved_seconds IS NOT NULL
    SQL
  end

  def down
    remove_column :ships, :hour_pawns
    remove_column :users, :pawn_seconds_carry
    remove_column :lock_ins, :pays_on_approval
  end
end
