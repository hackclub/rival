# Picking the prize you're saving for (shop "Save for this", Mr. P's tour,
# the "go bigger" choice on Projects), or dropping it.
class GoalsController < DashboardController
  def update
    item = ShopItem.available.find(params.require(:shop_item_id))
    current_user.update!(goal_shop_item: item, goal_set_at: Time.current)
    redirect_back_or_to shop_path, notice: "Saving for #{item.name}. Every hour you code gets you closer."
  end

  def destroy
    current_user.update!(goal_shop_item: nil, goal_set_at: nil)
    redirect_back_or_to shop_path, notice: "Goal cleared. Pick a new one whenever you like."
  end
end
