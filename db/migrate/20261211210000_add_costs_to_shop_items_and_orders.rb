# What prizes cost Hack Club, in cents, so pawns can be priced from it
# (Economy::PAWN_DOLLARS) and the admin dashboard can show cost per hour.
class AddCostsToShopItemsAndOrders < ActiveRecord::Migration[8.1]
  def change
    add_column :shop_items, :cost_cents, :integer
    add_column :orders, :cost_cents, :integer # what the item cost when ordered
  end
end
