# Ordering from the shop, and cancelling your own order while it's pending.
class OrdersController < DashboardController
  def create
    item = ShopItem.available.find_by(id: params.expect(:shop_item_id))
    return redirect_to(shop_path, alert: "That item isn't in the shop any more.") unless item

    order = Order.place!(user: current_user, item:)
    Analytics.track(current_user, "order_placed", price: order.price)
    redirect_to shop_path(anchor: "orders"), notice: "Ordered #{order.item_name}! It's waiting for review. Your pawns come back if it isn't approved."
  rescue ActiveRecord::RecordInvalid => error
    redirect_to shop_path, alert: error.record.errors.full_messages.to_sentence + "."
  end

  def cancel
    order = current_user.orders.find(params[:id]) # only ever your own
    order.cancel!
    redirect_to shop_path(anchor: "orders"), notice: "Cancelled #{order.item_name}. You got #{order.price} pawns back.", status: :see_other
  rescue Order::Closed => error
    redirect_to shop_path(anchor: "orders"), alert: error.message, status: :see_other
  end
end
