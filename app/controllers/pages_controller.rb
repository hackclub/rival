class PagesController < ApplicationController
  SHOP_PREVIEW_LIMIT = 40

  # Signed-in people go straight to their projects, where sign-in lands them.
  def home
    return redirect_to projects_path if signed_in?

    @shop_items = ShopItem.available.cheapest_first.with_attached_image.limit(SHOP_PREVIEW_LIMIT).to_a
  end
end
