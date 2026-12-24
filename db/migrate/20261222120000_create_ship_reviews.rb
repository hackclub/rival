# Reviewing ships: every decision a reviewer makes on a ship (ship_reviews,
# kept for good), and the latest note on the ship itself so the maker can
# read it.
class CreateShipReviews < ActiveRecord::Migration[8.1]
  def change
    create_table :ship_reviews do |t|
      t.references :ship, null: false, foreign_key: { on_delete: :cascade }
      t.references :reviewer, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :action, null: false
      t.text :note
      t.datetime :created_at, null: false
    end

    add_column :ships, :review_note, :text
    add_column :ships, :reviewed_at, :datetime
  end
end
