require "test_helper"

class PublicStatsTest < ActiveSupport::TestCase
  START = Program::DATES.begin

  setup do
    @fiona = users(:fiona)
    @boss = users(:boss)
  end

  def coded(user, day, seconds) = DailyActivity.create!(user:, day:, seconds:, fetched_at: Time.current)

  test "exact numbers, even small ones" do
    travel_to Program::STATS_DAY_ONE do
      stats = PublicStats.new.to_h

      assert_equal 1, stats[:day], "day 1 is Dec 14, not Dec 1"
      assert_equal 2, stats[:totals][:builders], "the two projects in the fixtures"
      assert_equal 0.0, stats[:totals][:hours]
      assert_equal [ 2, 2, 0 ], stats[:funnel].first(3).map { it[:count] }
      assert_equal 1.0, stats[:funnel].first[:share]
      assert_nil stats[:streaks][:longest], "nobody's on a streak"
      assert_empty stats[:prizes]
    end
  end

  test "totals, the funnel, each day and the streaks" do
    @fiona.update!(hackatime_uid: "1", hackatime_access_token: "token")
    projects(:knight_rider).update_columns(hackatime_projects: [ "bot" ])
    3.times { coded(@fiona, START + it, 4 * 3600) }
    coded(@boss, START + 1, 1800)

    travel_to START + 3 do
      stats = PublicStats.new.to_h

      assert_equal 12.5, stats[:totals][:hours]
      assert_equal [ 2, 2, 1, 1, 2, 1, 1, 0, 0 ], stats[:funnel].map { it[:count] }
      assert_equal [ 4.0, 1 ], stats[:daily][0].values_at(:hours, :builders)
      assert_equal [ 4.5, 2 ], stats[:daily][1].values_at(:hours, :builders)
      assert stats[:daily][4][:future]
      assert_equal [ 1, 3 ], stats[:streaks].values_at(:on_streak, :longest), "Fiona's three days; the boss's streak broke"
      assert_equal 1, stats[:streaks][:pieces].find { it[:label] == "Knight" }[:people]
    end
  end

  test "red-flagged Hackatime hours are left out" do
    @boss.update!(hackatime_trust_level: "red")
    coded(@boss, START, 7200)

    travel_to START + 1 do
      assert_equal 0.0, PublicStats.new.to_h[:totals][:hours]
    end
  end

  test "prizes people are saving for and have ordered, most wanted first" do
    deck = ShopItem.create!(name: "Sticker pack", description: "Stickers.", price: 2, category: "swag")
    pi = ShopItem.create!(name: "Raspberry Pi", description: "A Pi.", price: 20, category: "hardware")
    @fiona.update!(goal_shop_item: pi)
    @boss.update!(goal_shop_item: pi, pawns: 5)
    Order.place!(user: @boss, item: deck)

    prizes = PublicStats.new.to_h[:prizes]
    assert_equal [ [ "Raspberry Pi", 2, 0 ], [ "Sticker pack", 0, 1 ] ], prizes.map { it.values_at(:label, :saving, :ordered) }
  end
end
