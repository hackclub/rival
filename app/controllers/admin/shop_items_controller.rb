class Admin::ShopItemsController < Admin::BaseController
  before_action :set_item, only: %i[ edit update destroy ]

  def index
    @items = ShopItem.with_attached_image.order(:category, :price, :id)
  end

  def new
    @item = ShopItem.new(available: true)
  end

  def create
    @item = ShopItem.new(item_params)
    if @item.save
      log("added")
      redirect_to admin_shop_items_path, notice: "#{@item.name} is in the shop."
    else
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @item.update(item_params)
      log("updated")
      redirect_to admin_shop_items_path, notice: "Saved #{@item.name}."
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @item.destroy!
    log("deleted")
    redirect_to admin_shop_items_path, notice: "#{@item.name} was removed from the shop.", status: :see_other
  end

  private

  def set_item
    @item = ShopItem.find(params[:id])
  end

  def item_params
    params.expect(shop_item: %i[ name description price cost_dollars category available image ])
  end

  def log(action)
    Rails.logger.info("[admin] user #{current_user.id} #{action} shop item #{@item.id}")
  end
end
