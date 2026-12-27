class Admin::DashboardController < Admin::BaseController
  def index
    @user_count = User.count
    @project_count = Project.count
    @reviewable_ship_count = Ship.reviewable.count
    @shop_item_count = ShopItem.count
    @pending_order_count = Order.pending.count
    @economy = Economy.report
  end
end
