# Admins can ban someone, saying why (User#ban!).
class AddBansToUsers < ActiveRecord::Migration[8.1]
  def change
    change_table :users, bulk: true do |t|
      t.datetime :banned_at
      t.string :ban_reason
      t.references :banned_by, foreign_key: { to_table: :users, on_delete: :nullify }
    end
  end
end
