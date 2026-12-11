require "test_helper"

class LockInTest < ActiveSupport::TestCase
  setup do
    @fiona = users(:fiona)
    @bot = projects(:knight_rider)
    @bot.update_columns(hackatime_projects: [ "bot" ])
  end

  def activity(day, seconds) =
    DailyActivity.create!(user: @fiona, day:, hackatime_seconds: { "bot" => seconds, "other" => 99_999 }, fetched_at: Time.current)

  def ship! = Ship.create!(user: @fiona, project: @bot, name: "Bot", description: "B", repo_url: "https://github.com/a/b",
                           demo_url: "https://x.com", hackatime_seconds: 0)

  test "locks in a tier on a tracked project of theirs, once a week" do
    lock_in = LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 30)
    assert_equal 15, lock_in.bonus_pawns
    assert_equal Standings.current_week_start, lock_in.week_start

    assert_raises(ActiveRecord::RecordInvalid) { LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20) }
  end

  test "refuses other tiers, someone else's project, or one with no Hackatime projects" do
    assert_raises(ActiveRecord::RecordInvalid) { LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 5) }
    assert_raises(ActiveRecord::RecordInvalid) { LockIn.lock!(user: @fiona, project_id: projects(:boss_bot).id, target_hours: 20) }
    @bot.update_columns(hackatime_projects: [])
    assert_raises(ActiveRecord::RecordInvalid) { LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20) }
  end

  test "counts the project's hours from the day they locked in" do
    week = Standings.current_week_start
    travel_to week.in_time_zone("UTC") + 2.days + 12.hours do
      activity(week, 10 * 3600) # before locking in
      lock_in = LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20)
      activity(week + 2, 3 * 3600)
      assert_equal 3 * 3600, lock_in.counted_seconds
    end
  end

  test "a finished week pays once if the hours are in and it shipped, nothing otherwise" do
    week = Standings.current_week_start
    met = missed = nil
    travel_to week.in_time_zone("UTC") + 1.hour do
      met = LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20)
      missed = LockIn.lock!(user: users(:boss), project_id: projects(:boss_bot).tap { it.update_columns(hackatime_projects: [ "x" ]) }.id, target_hours: 20)
      activity(week + 1, 21 * 3600)
      ship!
      assert_raises(ArgumentError) { met.settle! }
    end

    travel_to week.in_time_zone("UTC") + 8.days + 1.hour do
      assert_difference -> { @fiona.reload.pawns }, 8 do
        LockIn.settle_due!
        LockIn.settle_due!
      end
      assert met.reload.met?
      assert_equal 21 * 3600, met.seconds
      assert_equal 0, missed.reload.paid_pawns
    end
  end

  test "hours without a ship don't pay" do
    week = Standings.current_week_start
    lock_in = travel_to(week.in_time_zone("UTC") + 1.hour) { LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20) }
    activity(week + 1, 25 * 3600)
    travel_to(week.in_time_zone("UTC") + 8.days + 1.hour) { lock_in.settle! }
    assert_equal 0, lock_in.reload.paid_pawns
  end

  test "not settled until the week has been over a day" do
    lock_in = LockIn.lock!(user: @fiona, project_id: @bot.id, target_hours: 20)
    travel_to(lock_in.ends_at + 1.hour) { LockIn.settle_due! }
    assert_nil lock_in.reload.settled_at
    travel_to(lock_in.ends_at + Standings::AWARD_AFTER) { LockIn.settle_due! }
    assert lock_in.reload.settled?
  end
end
