require "test_helper"

class UserBanTest < ActiveSupport::TestCase
  setup do
    @fiona, @admin = users(:fiona), users(:boss)
    @item = ShopItem.create!(name: "Pi", description: "A computer.", price: 40, category: "hardware")
    PawnTransaction.apply!(user: @fiona, amount: 100, reason: "test")
  end

  test "banning turns down their waiting orders and stops new ones, and can be undone" do
    order = Order.place!(user: @fiona, item: @item)
    @fiona.ban!(@admin, reason: " Faked   hours ")

    assert_equal [ "Faked hours", @admin ], @fiona.reload.then { [ it.ban_reason, it.banned_by ] }
    assert order.reload.rejected?
    assert_equal 100, @fiona.pawns
    assert_match "banned", assert_raises(ActiveRecord::RecordInvalid) { Order.place!(user: @fiona, item: @item) }.message
    assert_not @fiona.rankable?
    assert_not_includes User.rankable, @fiona
    assert_raises(Ship::NotShippable) { Ship.ship!(projects(:knight_rider)) }

    @fiona.unban!
    assert @fiona.rankable?
    assert Order.place!(user: @fiona, item: @item).pending?
  end

  test "an order that's still waiting can't be approved for someone banned" do
    order = Order.place!(user: @fiona, item: @item)
    @fiona.update!(banned_at: Time.current)
    assert_raises(Order::Closed) { order.reload.approve!(@admin) }
    assert order.reload.pending?
  end

  test "only admins ban, with a reason, never an admin, and once" do
    reviewer = User.create!(hca_id: "ident!rev", granted_roles: [ "reviewer" ])
    [ [ @fiona, reviewer, "No" ], [ @fiona, @admin, " " ], [ @fiona, @admin, "x" * 201 ], [ @admin, @admin, "Me" ] ].each do |user, by, reason|
      assert_raises(User::NotBannable) { user.ban!(by, reason:) }
      assert_not user.reload.banned?
    end
    reviewer.ban!(@admin, reason: "No")
    assert_not reviewer.can_review?
    assert_raises(User::NotBannable) { reviewer.ban!(@admin, reason: "Again") }
  end
end
