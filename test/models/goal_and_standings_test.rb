require "test_helper"

class GoalAndStandingsTest < ActiveSupport::TestCase
  setup do
    @fiona = users(:fiona)
    @pi = ShopItem.create!(name: "Raspberry Pi 5", description: "A tiny computer.", price: 100, category: "hardware")
    @laptop = ShopItem.create!(name: "Framework", description: "A laptop.", price: 900, category: "hardware")
  end

  test "goal counts saved, then what's left, then offers the next prize up" do
    @fiona.update!(goal_shop_item: @pi, pawns: 20)
    goal = Goal.for(@fiona)
    assert_equal :building, goal.stage
    assert_nil goal.next_up

    @fiona.update!(pawns: 60)
    assert_equal :closing, Goal.for(@fiona).stage
    assert_equal 40, Goal.for(@fiona).to_go
    assert_equal 32, Goal.for(@fiona).hours_to_go(1.25)

    @fiona.update!(pawns: 120)
    assert_equal :reached, Goal.for(@fiona).stage
    assert_equal @laptop, Goal.for(@fiona).next_up
  end

  test "no goal for an item that's gone from the shop" do
    @fiona.update!(goal_shop_item: @pi)
    @pi.update!(available: false)
    assert_nil Goal.for(@fiona.reload)
  end

  test "standings rank everyone by this week's hours with the streak multiplier, red accounts left out" do
    boss = users(:boss)
    week = Standings.current_week_start
    DailyActivity.create!(user: @fiona, day: week, seconds: 3600, multiplier: 1.5, fetched_at: Time.current)
    DailyActivity.create!(user: boss, day: week, seconds: 4000, multiplier: 1, fetched_at: Time.current)
    DailyActivity.create!(user: boss, day: week - 1, seconds: 99_999, multiplier: 1, fetched_at: Time.current) # last week

    standings = Standings.new
    assert_equal [ @fiona, boss ], standings.entries.map(&:user)
    assert_equal 5400, standings.entries.first.seconds
    assert_equal [ @fiona ], standings.around(boss, reach: 1).map(&:user) - [ boss ]

    boss.update!(hackatime_trust_level: "red")
    assert_equal [ @fiona ], Standings.new.entries.map(&:user)
  end

  test "a finished week's top 3 are paid once, only with enough hours" do
    last = Standings.current_week_start - 7
    DailyActivity.create!(user: users(:boss), day: last, seconds: Standings::PRIZE_MIN_SECONDS - 1, fetched_at: Time.current)
    DailyActivity.create!(user: @fiona, day: last, seconds: Standings::PRIZE_MIN_SECONDS, fetched_at: Time.current)

    assert_difference -> { @fiona.reload.pawns }, Standings::PRIZES.first do
      assert_no_difference -> { users(:boss).reload.pawns } do
        Standings.award!(last)
        Standings.award!(last)
      end
    end
    assert_raises(ArgumentError) { Standings.award!(Standings.current_week_start) }
  end

  test "shop items are priced from their cost at $4 a pawn unless given a price" do
    item = ShopItem.create!(name: "Pi", description: "Small.", category: "hardware", cost_dollars: "61.50")
    assert_equal 6150, item.cost_cents
    assert_equal 16, item.price
    assert_equal 9, ShopItem.create!(name: "Pin", description: "Pin.", category: "swag", cost_dollars: "5", price: 9).price
    assert_not ShopItem.new(name: "x", description: "x", category: "swag", price: 1, cost_dollars: "-1").valid?
  end

  test "economy report: pawns owed per hour shipped, at $4 a pawn" do
    Ship.create!(user: @fiona, name: "Bot", description: "B", repo_url: "https://github.com/a/b", demo_url: "https://x.com",
                 hackatime_seconds: 10 * 3600, streak_bonus_pawns: 1)
    report = Economy.report
    assert_equal 10.0, report.hours
    assert_equal 11, report.pawns
    assert_equal 4.4, report.dollars_per_hour
    assert_not report.over_target?
  end

  test "activity sync stores days and the streak on the user" do
    link_hackatime!(@fiona)
    projects(:knight_rider).update_columns(hackatime_projects: [ "bot" ])
    today = @fiona.today
    original = Hackatime.method(:seconds_by_project)
    Hackatime.define_singleton_method(:seconds_by_project) { |_user, from:, to:| { "bot" => 1200, "other" => 5000 } }

    @fiona.update_columns(created_at: today - 2)
    streak = ActivitySync.call(@fiona)
    assert_equal 4, streak.days # three days back plus today, 20 min each
    assert_equal 4, @fiona.reload.streak_days
    assert_equal 1200, @fiona.daily_activities.find_by(day: today).seconds
  ensure
    Hackatime.define_singleton_method(:seconds_by_project, original) if original
  end
end
