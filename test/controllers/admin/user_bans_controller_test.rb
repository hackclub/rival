require "test_helper"

class Admin::UserBansControllerTest < ActionDispatch::IntegrationTest
  setup { @fiona = users(:fiona) }

  test "an admin bans someone from their page, and lets them back" do
    item = ShopItem.create!(name: "Pi", description: "A computer.", price: 40, category: "hardware")
    PawnTransaction.apply!(user: @fiona, amount: 100, reason: "test")
    Order.place!(user: @fiona, item:)
    sign_in_as sub: users(:boss).hca_id

    get admin_orders_path
    assert_select "a[href='#{admin_user_path(@fiona, anchor: "ban")}']", "Ban…"
    get admin_user_path(@fiona)
    assert_select "form[action='#{ban_admin_user_path(@fiona)}'] input[name=reason][required]"

    patch ban_admin_user_path(@fiona), params: { reason: "" }
    assert_match "Say why", flash[:alert]
    patch ban_admin_user_path(@fiona), params: { reason: "Faked hours" }
    assert @fiona.reload.banned?
    get admin_user_path(@fiona)
    assert_select "blockquote", "Faked hours"
    post promote_admin_user_path(@fiona)
    assert_not @fiona.reload.admin?
    get admin_users_path
    assert_select ".flag", "Banned"

    patch unban_admin_user_path(@fiona)
    assert_not @fiona.reload.banned?
  end

  test "admins have no ban form, and nobody else can ban" do
    sign_in_as sub: users(:boss).hca_id
    get admin_user_path(users(:boss))
    assert_select "#ban", count: 0

    User.create!(hca_id: "ident!rev", granted_roles: [ "reviewer" ])
    [ "ident!fiona", "ident!rev" ].each do |sub|
      sign_in_as(sub:)
      patch ban_admin_user_path(@fiona), params: { reason: "Hi" }
      assert_response :not_found
    end
    assert_not @fiona.reload.banned?
  end

  test "someone banned only gets the ban page, wherever they go, and can sign out" do
    sign_in_as
    @fiona.ban!(users(:boss), reason: "Faked hours")
    [ projects_path, shop_path, standings_path, streak_path, admin_ships_path ].each do |path|
      get path
      assert_response :forbidden
      assert_select "h1", "Game over."
      assert_no_match "Faked hours", response.body
    end
    assert_no_difference(-> { Project.count + LockIn.count + Order.count }) do
      post projects_path, params: { project: { name: "Bot", description: "B" } }
      post lock_in_path, params: { project_id: projects(:knight_rider).id, target_hours: 20 }
    end
    delete logout_path
    assert_redirected_to root_path
  end
end
